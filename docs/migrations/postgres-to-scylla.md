# Postgres → ScyllaDB Migration Plan

The architecture document (BUILD_PLAN.md) calls for ScyllaDB once
write throughput on `messages` outgrows what a single Postgres
primary can carry. This document plans the cutover.

## When to do it

Trigger conditions (any one is enough):

- Sustained write rate to `messages` > **5,000 inserts / sec**.
- p99 insert latency > **50 ms** under steady load.
- Single-digit free space % on `pg_data` after vertical scaling.

Below those thresholds, RDS Postgres 16 with read replicas + a
partitioned `messages` table (by month) is the right answer.

## Scope of the migration

**Move to Scylla:**

- `messages` (high-volume append-only, time-series shape)
- `message_inbox` (per-user fan-out)
- `conversation_events` (event-sourced log)

**Keep on Postgres:**

- `users`, `accounts`, `auth_*`
- `conversations`, `conversation_members`, `conversation_invites`
- `media`
- `user_keys`, `conversation_keys`
- `push_devices`, `devices`, `calls`

The split rule of thumb: anything where we run joins, transactions,
or unique constraints stays on Postgres. ScyllaDB owns the firehose
data with denormalised access patterns.

## Target schema

CQL (DDL, illustrative):

```cql
CREATE KEYSPACE messaging WITH replication = {
  'class': 'NetworkTopologyStrategy',
  'us-east-1': 3
};

CREATE TABLE messaging.messages_by_conversation (
  conversation_id  uuid,
  seq              bigint,        -- monotonic per conversation
  message_id       uuid,
  sender_id        uuid,
  content_type     text,
  body_ciphertext  blob,
  client_msg_id    uuid,
  media_id         uuid,
  inserted_at      timestamp,
  edited_at        timestamp,
  deleted_at       timestamp,
  PRIMARY KEY ((conversation_id), seq)
) WITH CLUSTERING ORDER BY (seq DESC)
  AND default_time_to_live = 0
  AND compaction = { 'class': 'TimeWindowCompactionStrategy', 'compaction_window_size': 1, 'compaction_window_unit': 'DAYS' };

CREATE TABLE messaging.inbox_by_user (
  user_id          uuid,
  conversation_id  uuid,
  seq              bigint,
  message_id       uuid,
  inserted_at      timestamp,
  PRIMARY KEY ((user_id), conversation_id, seq)
) WITH CLUSTERING ORDER BY (conversation_id ASC, seq DESC);

CREATE TABLE messaging.events_by_conversation (
  conversation_id  uuid,
  seq              bigint,
  event_type       text,
  actor_id         uuid,
  payload          blob,
  inserted_at      timestamp,
  PRIMARY KEY ((conversation_id), seq)
) WITH CLUSTERING ORDER BY (seq DESC);
```

**Why these partition keys:**

- `messages_by_conversation` partitioned by `conversation_id` so all
  messages for a chat are on one partition (sorted by seq desc for
  fast tail reads, which is 99% of the access pattern). Hot partition
  risk: a 10K-member supergroup shouts. Mitigations: cap group size
  (8 in Phase 11; we'll need to rethink for >1K), or shard by
  `(conversation_id, seq // 10_000)` if hot enough.
- `inbox_by_user` partitioned by `user_id` so a user's full inbox
  fans out from a single partition.
- `events_by_conversation` mirrors `messages_by_conversation` since
  the access pattern is identical.

## Migration phases

### 0. Pre-work (1 week)

- Add a `Messaging.MessageStore` adapter behaviour with two
  implementations: `Postgres` (current) and `Scylla` (new). All call
  sites in `Messaging.Conversations` go through the adapter. **No
  behaviour change yet.**
- Decide the Scylla driver: `xandra` (pure-Erlang, BEAM-native;
  already used in production by several Erlang shops). Avoid
  `cqerl` (older).

### 1. Stand up Scylla cluster (1 week)

- Either ScyllaDB Cloud (managed) or self-host with the official
  Operator on EKS. Cloud is cheaper to set up; self-host is cheaper
  per-month at high scale.
- Provision 3 nodes minimum (RF=3). i4g.large for staging,
  i4g.xlarge to start in production.
- Network: VPC-peered with the messaging VPC, no internet exposure.
  Auth via mTLS or username/password — Scylla does not have IAM
  integration; secrets live in Secrets Manager.
- Run the schema DDL above; sanity-test with a few inserts via
  `cqlsh`.

### 2. Dual-write (2 weeks)

- Flip a feature flag (`:messaging, :dual_write_messages, true`)
  that, on every successful Postgres insert in
  `Messaging.Conversations.send_message/2`, also enqueues a job to
  write to Scylla. Failures log + alarm but don't fail the request.
- Backfill historical messages with a streaming script that
  paginates `messages` by `(conversation_id, seq)` and writes to
  `messages_by_conversation`. Estimated runtime at the 5K-rps
  threshold: ~24h for a 250M-row table on a single 4-node Scylla
  cluster.
- Verify: spot-check 10K random `(conversation_id, seq)` pairs
  exist in both stores with identical payloads.

### 3. Read shadow (1 week)

- Adapter gains a `:shadow_read` mode: every read goes to Postgres
  AND Scylla, results are diffed in the background. Mismatches log.
- Tune until mismatch rate is ≤ 0.001%.

### 4. Cutover (1 day, off-peak)

- Switch `MessageStore` reads to Scylla. Writes stay dual.
- Watch error rates + latency for 24h.

### 5. Drop Postgres writes (1 week)

- Disable the dual-write flag. Postgres `messages` table becomes
  read-only (we keep it for ~30 days as a safety net).
- After 30 days: `DROP TABLE messages, message_inbox,
conversation_events;` — separate change-control gate.

## Rollback

At any point before step 5, rolling back is "flip the adapter to
Postgres reads." Postgres is the source of truth throughout the
shadow + dual-write phase. After step 5 the rollback window closes
within 30 days.

## Operational notes

- Scylla compaction tuning: TWCS for `messages_by_conversation` aligns
  with the time-series access pattern; STCS for the inbox table.
- Backups: Scylla Manager handles snapshot + S3 upload daily.
  Documented in `docs/RUNBOOK.md` once the cluster is real.
- Monitoring: Scylla Monitoring Stack (Prometheus + Grafana) — separate
  from the AWS CloudWatch dashboards.
- On-call: pager runbook for Scylla node loss, RF-mismatch, repair
  failures. Add a section to RUNBOOK.md when this work starts.

## Cost estimate

| Component     | $/mo (3-node staging) | $/mo (5-node prod) |
| ------------- | --------------------- | ------------------ |
| Scylla Cloud  | ~$700                 | ~$2,500            |
| Self-host EKS | ~$500                 | ~$1,800            |
| Backups (S3)  | $20                   | $200               |

The MVP/RDS path is cheaper until ~$2k/month of write throughput;
beyond that point Scylla starts pulling ahead because writes are O(N
nodes) rather than O(1 primary).

---

**Status as of Phase 13 commit**: this document is the plan. No
infrastructure created yet; no adapter behaviour yet; cutover
estimated > 6 months out.
