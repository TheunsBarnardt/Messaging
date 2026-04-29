# Phase 7 Summary — Media Pipeline

## What Was Implemented

End-to-end image attachments: pick from library → resize/strip EXIF → presigned PUT to MinIO/S3 → server-confirmed completion → `message:send` with `media_id` → live channel broadcast → presigned GET on the receiver.

### Task 7.1 — Schema + S3 client

- New migration `create_media`: enums `media_status` (`pending|uploaded|failed`), `media_kind` (`image|video|audio|file`); columns for owner, conversation, content_type, s3_key, sizes, dimensions, duration. Adds `media_id` FK on `messages`.
- Backend deps: `ex_aws ~> 2.5`, `ex_aws_s3 ~> 2.5`, `sweet_xml`, `hackney`
- ExAws config in `config/config.exs` points at the dev MinIO container; `:messaging, :media` carries bucket name, public URL, TTLs, and a max byte size (50 MB)

### Task 7.2 — `Messaging.Media` context

- `Messaging.Media.Asset` schema with `create_changeset`, `complete_changeset`, `fail_changeset`
- Public API:
  - `request_upload/2` — allocates a row, returns presigned PUT URL valid for 15 minutes; if `conversation_id` is supplied the caller must be a member
  - `complete_upload/3` — HEAD's the S3 key to verify bytes are present, then marks the row `:uploaded`. Idempotent (returns existing asset on second call).
  - `download_url/2` — short-lived presigned GET (1 hour); allowed only for the owner or any member of the asset's conversation; refuses if not yet uploaded
  - `get/1`
- Public-host rewrite: ExAws's internal config (used to talk to MinIO inside the network) is overridden with `:messaging, :media, :public_url` so the URLs returned to clients are reachable from the emulator/phone.
- 6 integration tests in `test/messaging/media_test.exs` (tag `:integration`) — including a full round-trip upload + HEAD + download against the dev MinIO

### Task 7.3 — HTTP API (`MessagingWeb.MediaController`)

Routes (all authed):

- `POST /api/v1/media/uploads` — body `{kind, content_type, conversation_id?}`, returns `{upload: {id, kind, content_type, upload_url, expires_at}}`
- `POST /api/v1/media/uploads/:id/complete` — body `{byte_size?, sha256?, width?, height?, duration_ms?}`, returns the updated asset
- `GET /api/v1/media/:id/url` — returns `{url, content_type, byte_size, expires_at}`
- 3 controller tests verify the round-trip via the API surface

### Task 7.4 — Channel: media messages

- `ConversationChannel.message:send` accepts `media_id` (with or without a `body` caption)
- New `validate_media/3` ensures: media exists, owner == sender, status is `:uploaded`, `conversation_id` matches (or is `nil`)
- `ConversationServer.render_message/1` includes `media_id` in payloads
- `Conversations.insert_message/4` propagates `media_id`
- Failure modes return clean error codes: `media_not_found`, `media_not_owner`, `media_not_uploaded`, `media_wrong_conversation`

### Task 7.5 — Mobile: image picker + upload

- New deps (via `expo install`): `expo-image-picker`, `expo-image-manipulator`, `expo-file-system`, `expo-image`
- `app.json` plugins: `expo-image-picker` with photo/camera permission strings (Android & iOS)
- `src/media/image_upload.ts`:
  - Permission flow → image picker (no editing, EXIF stripped via `exif: false`)
  - Resize: longest edge to ≤1920 px, JPEG quality 0.85
  - PUT directly to S3 via `FileSystem.uploadAsync` (legacy API on SDK 54 — note below)
  - Server completion call with byte size + dimensions
- API client gained `createUpload`, `completeUpload`, `mediaDownloadUrl`

### Task 7.6 — Image bubbles in chat

- `src/ui/MediaImage.tsx` — resolves a `mediaId` to a presigned URL on mount, renders via `expo-image` with crossfade
- ChatScreen has an attach button (📷) next to the composer; while uploading shows a spinner
- Optimistic `image` row inserted at `seq=1_000_000_000` with the local file URI so the bubble renders immediately
- Live channel `message:new` replaces the optimistic row when the server acks
- Image bubbles use `imageBubble` style (different padding/border than text bubbles); send-status tick suppressed for images

### Local DB updates

- `messages.media_id TEXT` column (idempotent ALTER)
- `repo.upsertMessage` propagates `media_id`
- Drizzle schema mirror updated

### Test summary

**109 tests, 0 failures** across the suite (Phase 6 had 100; +9 new):

- `test/messaging/media_test.exs` — 6 integration tests (request, round-trip, owner auth, member auth, non-uploaded refusal)
- `test/messaging_web/controllers/media_controller_test.exs` — 3 tests (presigned URL, kind validation, complete + download flow)

## Deviations from Plan

| Deviation                                                | Reason                                                                                                                                                                                                          |
| -------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Simple presigned PUT instead of tus.io resumable         | Tus is significant infrastructure (Phoenix endpoint implementing the protocol, finalisation hooks). Fine for a v1 — files <50 MB on cellular finish in seconds; we'll add resumable when video lands.           |
| No server-side ffmpeg pipeline (thumbnails, transcoding) | Server-side processing requires a worker tier (Oban) plus ffmpeg in the build image. Belongs naturally in Phase 14 (production infra) or as a follow-up alongside push notifications when async workers arrive. |
| Voice notes (Opus + waveform) not implemented            | The plan covers them but they need a different recorder (`expo-audio`), waveform calc, and a player UI. Will add after E2E (Phase 8) so we don't have to migrate twice.                                         |
| Pre-encryption of bytes deferred                         | Phase 8 (MLS) defines the cipher boundary. The `body_ciphertext`/`body_plaintext` columns on `messages` will mirror an `Asset` whose bytes are already encrypted.                                               |
| HEIC→JPEG mentioned in plan                              | Handled implicitly by `expo-image-manipulator`'s `format: SaveFormat.JPEG` — it accepts whatever the OS gallery returns and outputs JPEG, so HEIC inputs are converted on-device.                               |
| `expo-file-system` legacy API                            | SDK 54 ships a new modern API alongside the legacy one. `uploadAsync` (used here) is on the legacy module. Migrate to the modern API if/when SDK 55+ removes the legacy export.                                 |

## What Was Deferred

| Item                                                                                 | When                                                                                                                                                                  |
| ------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Voice notes (record + Opus + waveform + player)                                      | Follow-up after Phase 8                                                                                                                                               |
| Video attachments (transcode + thumbnail)                                            | Phase 14                                                                                                                                                              |
| tus.io resumable uploads                                                             | Phase 14 — needed for unreliable cellular video uploads                                                                                                               |
| Server-side image thumbnails (300 px / 1080 px variants)                             | Phase 14 (Oban worker)                                                                                                                                                |
| In-memory cache of presigned download URLs                                           | Optimisation; current implementation re-hits the server each time `MediaImage` mounts                                                                                 |
| Tap-to-fullscreen image viewer                                                       | Polish — easy to add with `react-native-image-viewer` or hand-rolled modal                                                                                            |
| Media offline queue (retry the `message:send` call when connection drops mid-attach) | Current design routes media sends through the live channel; bytes are already on S3, so a retry just re-sends `message:send`. Add to the outbox if reliability bites. |
| OpenAPI schemas for media endpoints                                                  | Same as Phase 4 — alongside other deferred OpenAPI work                                                                                                               |

## Known Issues / Tech Debt

- `Media.head_object/1` reads `Content-Length` to populate `byte_size` if the client didn't supply one. ExAws normalises header keys on some adapters but not others; the code handles both `"Content-Length"` and `"content-length"` defensively.
- `pickResizeAndUploadImage` uses `expo-file-system/legacy`. If SDK 55+ removes legacy, swap to `File.size` from the new modern API.
- `MediaImage` re-fetches the presigned URL every time the component mounts. For chat screens the URL is only valid for 60 minutes; a long-lived chat will need a refresh-on-403 retry. Acceptable for now.
- The `@ts-expect-error` on the `media_id` field of `MessageSendRequest` in `ChatScreen.sendImage` should disappear once the protocol package's `MediaMessageSendRequest` is wired into `MessagingSocket.conversationChannel().sendMessage()` properly.
- Channel-side validation hits the database on every send; cache the asset within the conversation actor for the duration of the send if it shows up in the smoke test.
- Direct (non-conversation) media uploads (e.g. avatar uploads) are supported by the schema (`conversation_id` is nullable) but no UI consumes them yet.

## Verification

```bash
# Backend
cd apps/api
mix ecto.migrate                                              # 1 new migration
mix test                                                      # 109 tests, 0 failures
mix test test/messaging/media_test.exs --include integration  # 6 integration tests

# Mobile
cd apps/mobile
pnpm typecheck                                                # 0 errors
pnpm exec expo prebuild --platform android --clean
pnpm exec expo run:android                                    # ~5 min incremental
```

Manual on emulator (after `make dev.infra` and `mix phx.server`):

1. Sign in
2. Open any chat → tap 📷 → pick an image → it appears in the conversation as an image bubble
3. Recipient (signed in on another device or web) sees the image arrive in real-time via the channel
