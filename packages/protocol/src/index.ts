/**
 * Shared client/server protocol types for the messaging app.
 * Mirrors the JSON shapes emitted by Phoenix controllers and channels.
 */

// ---------------------------------------------------------------------------
// Core domain
// ---------------------------------------------------------------------------

export type Uuid = string;

export type ContentType = 'text' | 'image' | 'video' | 'audio' | 'file' | 'system';

export type ConversationType = 'direct' | 'group';

export type Role = 'owner' | 'admin' | 'member';

export interface User {
  id: Uuid;
  phone_e164: string;
  display_name: string | null;
  avatar_url: string | null;
}

export interface ConversationSummary {
  id: Uuid;
  type: ConversationType;
  name?: string | null;
  avatar_url?: string | null;
  last_message_seq: number;
  last_message_at: string | null;
}

export interface Group extends ConversationSummary {
  type: 'group';
  settings: Record<string, unknown>;
  created_by: Uuid | null;
}

export interface Member {
  user_id: Uuid;
  role: Role;
  joined_at: string;
  last_read_seq: number;
}

export interface Message {
  id: Uuid;
  conversation_id: Uuid;
  sender_id: Uuid | null;
  seq: number;
  content_type: ContentType;
  body_plaintext?: string | null;
  body_ciphertext?: string | null;
  client_msg_id?: string | null;
  media_id?: Uuid | null;
  inserted_at: string;
  edited_at: string | null;
  deleted_at: string | null;
}

// ---------------------------------------------------------------------------
// REST: auth
// ---------------------------------------------------------------------------

export interface RequestOtpRequest {
  phone: string;
}
export interface RequestOtpResponse {
  challenge_id: Uuid;
}

export interface VerifyOtpRequest {
  phone: string;
  code: string;
}
export interface SessionResponse {
  access_token: string;
  refresh_token: string;
  access_expires_at: string;
  refresh_expires_at: string;
  user: User;
}

export interface RefreshRequest {
  refresh_token: string;
}
export interface RefreshResponse {
  access_token: string;
  access_expires_at: string;
}

// ---------------------------------------------------------------------------
// REST: groups
// ---------------------------------------------------------------------------

export interface CreateGroupRequest {
  name: string;
  avatar_url?: string;
  settings?: Record<string, unknown>;
  member_ids?: Uuid[];
}

export interface GroupResponse {
  group: Group;
}

export interface GroupWithMembersResponse {
  group: Group;
  members: Member[];
}

export interface CreateInviteRequest {
  expires_at?: string;
  max_uses?: number;
}

export interface InviteResponse {
  invite: {
    id: Uuid;
    token: string;
    expires_at: string | null;
    max_uses: number | null;
    use_count: number;
    revoked_at: string | null;
  };
}

// ---------------------------------------------------------------------------
// Channels: events
// ---------------------------------------------------------------------------

export interface SyncInitial {
  conversations: ConversationSummary[];
  unread_counts: Record<Uuid, number>;
}

export interface SyncSinceRequest {
  conversation_id: Uuid;
  since_seq: number;
}
export interface SyncSinceResponse {
  messages: Message[];
}

export interface MessageSendRequest {
  /** Plaintext body — kept for the dev path. New clients should use `body_ciphertext`. */
  body?: string;
  /** Base64 of the encrypted message body (Phase 8+). */
  body_ciphertext?: string;
  client_msg_id: string;
  content_type?: ContentType;
  media_id?: Uuid;
}
export interface MessageSendAck {
  server_msg_id: Uuid;
  seq: number;
}

export interface ReadCursorRequest {
  seq: number;
}

export interface InboxNew {
  conversation_id: Uuid;
  seq: number;
  message_id: Uuid;
}

export interface MemberEventPayload {
  user_id: Uuid;
  actor_id: Uuid;
}

// ---------------------------------------------------------------------------
// Linked devices (Phase 12)
// ---------------------------------------------------------------------------

export interface DeviceSummary {
  id: Uuid;
  name: string | null;
  platform: string | null;
  user_agent: string | null;
  ip_address: string | null;
  last_seen_at: string;
  created_at: string;
}

export interface DeviceLinkCode {
  code: string;
  expires_at: string;
}

// ---------------------------------------------------------------------------
// Calls (Phase 11)
// ---------------------------------------------------------------------------

export type CallKind = 'audio' | 'video';
export type CallStatus = 'ringing' | 'active' | 'ended' | 'missed' | 'declined';

export interface Call {
  id: Uuid;
  conversation_id: Uuid;
  initiator_id: Uuid;
  room_name: string;
  kind: CallKind;
  status: CallStatus;
  started_at: string | null;
  ended_at: string | null;
  inserted_at: string;
}

export interface CallSession {
  call: Call;
  /** LiveKit JWT for the calling user. */
  token: string;
  /** LiveKit WS URL (e.g. `ws://localhost:7880`). */
  ws_url: string;
}

export interface CallInvitePayload {
  call_id: Uuid;
  conversation_id: Uuid;
  room_name: string;
  kind: CallKind;
  initiator_id: Uuid;
  initiator_name: string | null;
  initiated_at: string;
}

export interface CallEndedPayload {
  call_id: Uuid;
  conversation_id: Uuid;
  status: CallStatus;
}

export interface CallActivePayload {
  call_id: Uuid;
  conversation_id: Uuid;
  room_name: string;
}

// ---------------------------------------------------------------------------
// Media
// ---------------------------------------------------------------------------

export type MediaKind = 'image' | 'video' | 'audio' | 'file';
export type MediaStatus = 'pending' | 'uploaded' | 'failed';

export interface CreateUploadRequest {
  kind: MediaKind;
  content_type: string;
  conversation_id?: Uuid;
}

export interface CreateUploadResponse {
  upload: {
    id: Uuid;
    kind: MediaKind;
    content_type: string;
    upload_url: string;
    expires_at: string;
  };
}

export interface CompleteUploadRequest {
  byte_size?: number;
  sha256?: string;
  width?: number;
  height?: number;
  duration_ms?: number;
}

export interface MediaAsset {
  id: Uuid;
  kind: MediaKind;
  status: MediaStatus;
  content_type: string;
  byte_size: number | null;
  width: number | null;
  height: number | null;
  duration_ms: number | null;
}

export interface MediaAssetResponse {
  asset: MediaAsset;
}

export interface DownloadUrlResponse {
  url: string;
  content_type: string;
  byte_size: number | null;
  expires_at: string;
}

// Extends Phase 5 — MessageSendRequest now optionally carries a media_id.
export interface MediaMessageSendRequest extends MessageSendRequest {
  media_id?: Uuid;
}

// ---------------------------------------------------------------------------
// Errors
// ---------------------------------------------------------------------------

export interface ApiError {
  error: {
    code: string;
    message?: string;
    errors?: Record<string, string[]>;
  };
}
