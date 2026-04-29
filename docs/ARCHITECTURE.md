# Architecture

## Locked Decisions

These decisions are **made**. Do not re-litigate them mid-build. If you think one is wrong, raise it at a phase checkpoint.

| Layer                      | Choice                                                                            | Why                                                                                                  |
| -------------------------- | --------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Realtime backend           | **Elixir + Phoenix** (latest stable, currently 1.7.x)                             | Proven at WhatsApp/Discord scale; per-user/per-group GenServer model maps the domain                 |
| Persistent message store   | **ScyllaDB** (production); **Postgres** (dev/MVP)                                 | Scylla is wire-compatible with Cassandra, handles fan-out writes; Postgres is fine until ~500K users |
| Metadata DB                | **PostgreSQL 16+**                                                                | Users, groups, memberships, key material, billing                                                    |
| Cache / presence / pub-sub | **Redis 7+** (cluster mode in prod)                                               | Presence TTLs, rate limiting, ephemeral state                                                        |
| Object storage             | **S3-compatible** (AWS S3 in prod, MinIO in dev)                                  | Media files, encrypted backups                                                                       |
| CDN                        | **CloudFront** (or Cloudflare)                                                    | Media delivery                                                                                       |
| Mobile                     | **React Native + Expo** (development build, not managed)                          | Single codebase, native modules where needed                                                         |
| Web client                 | **Next.js 14+ (App Router) + TypeScript**                                         | SSR for marketing, CSR for app shell                                                                 |
| Desktop                    | **Tauri** wrapping the web client                                                 | Smaller and faster than Electron                                                                     |
| E2E encryption             | **MLS** (RFC 9420) via `openmls` (Rust, FFI'd)                                    | Modern standard, scales to large groups                                                              |
| Calls                      | **LiveKit** (self-hosted SFU)                                                     | Open source, production-grade WebRTC SFU                                                             |
| Push notifications         | **APNs** (iOS) + **FCM** (Android) — direct, no wrapper                           | At our scale, wrappers add cost without value                                                        |
| Auth                       | **Phone-number based** with SMS OTP via Twilio                                    | WhatsApp parity                                                                                      |
| CI/CD                      | **GitHub Actions** + **EAS Build** (mobile) + **Fly.io** or **AWS ECS** (backend) | Standard, well-documented                                                                            |
| Observability              | **OpenTelemetry** → **Grafana Cloud** (or self-hosted Grafana stack)              | Vendor-neutral, scales                                                                               |
| Error tracking             | **Sentry**                                                                        | Universal                                                                                            |
| Feature flags              | **PostHog** (also handles product analytics)                                      | Two birds                                                                                            |

## Repo Layout (Monorepo)

```
/apps
  /api          # Phoenix backend
  /mobile       # React Native app
  /web          # Next.js web client
  /desktop      # Tauri wrapper (later phase)
/packages
  /protocol     # Shared TS types for client-server protocol
  /crypto       # MLS / Signal Protocol bindings
  /ui           # Shared UI components (RN + Web via Tamagui)
/infra
  /terraform    # Cloud infrastructure
  /k8s          # Kubernetes manifests (for production scale)
  /docker       # Local dev compose files
/docs
  /phases       # Phase summaries
  /adr          # Architecture decision records
  /runbooks     # On-call runbooks
```
