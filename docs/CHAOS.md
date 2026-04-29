# Chaos Engineering Playbook

Per BUILD_PLAN.md Phase 14 we want to prove the system survives:

- a random ECS task crash
- a Postgres primary failover
- a network partition between the API and Redis
- a network partition between the API and S3
- LiveKit task crash mid-call

Each scenario has an experiment (the action), a pre-condition (what
must be true to start), an expected outcome (what we'd accept as
"passes the chaos test"), and a recovery path (what we do if the
expected outcome doesn't materialise).

> **Status as of Phase 14**: these are documented experiments, not
> automated runs. Tooling: [AWS FIS](https://aws.amazon.com/fis/) for
> ECS / RDS / network injection; manual `kubectl` not applicable
> (we're on Fargate).

---

## 1. Random ECS task kill

**Experiment**: `aws ecs stop-task --task <random task arn>` against
an api task during steady-state load.

**Pre-condition**: minimum 2 healthy api tasks.

**Expected**: ALB drains the killed target within `deregistration_delay`
(30 s); the autoscaler launches a replacement; total error rate stays
under 0.1% of requests for the duration of the gap.

**Failure modes / recovery**:

- If 5xx spikes above 1%, suspect the ALB health-check is too lax.
  Tighten `unhealthy_threshold` from 3 to 2.
- If WebSocket reconnects pile up, suspect the Phoenix client
  reconnect-after schedule isn't backing off. Bump the second-attempt
  delay.

**Cadence**: weekly in staging once running.

---

## 2. Postgres failover

**Experiment**: AWS Console → RDS → Reboot instance with failover.
This promotes the multi-AZ standby and the writer endpoint flips.

**Pre-condition**: Multi-AZ enabled (`production.tfvars` only).

**Expected**: Phoenix logs an `Ecto` connection failure, Ecto's
connection pool reconnects within ~30 s. Inserts in flight return 5xx
to the client; clients retry on their own.

**Failure modes / recovery**:

- If the pool doesn't reconnect, the Repo is stuck — restart the api
  service.
- If inserts surface as "duplicate key" instead of timeout, that
  means the write went through _before_ the failover but the ack
  was lost. The `messages` table's natural dedup
  (`(conversation_id, seq)` plus `client_msg_id`) absorbs this.

**Cadence**: monthly in staging.

---

## 3. Redis partition

**Experiment**: Drop ingress on the Redis SG temporarily — use
AWS FIS or an `aws ec2 revoke-security-group-ingress` against the api SG.

**Pre-condition**: api → Redis traffic is steady (rate limiting
active).

**Expected**: rate limiter degrades — Hammer falls back to permissive
mode. Refresh-token revocation lookups time out; users stay signed
in but cannot mint new sessions until Redis recovers. No 5xx spike
on the message path (it doesn't depend on Redis).

**Failure modes / recovery**:

- If 5xx on `/auth/refresh` exceeds 1%, the request handler isn't
  swallowing the timeout. Patch.
- If the hammer fallback isn't permissive (current state: it
  depends on the backend; ETS backend keeps working in isolation,
  the Redis backend becomes the worry once we switch in Phase 13's
  prod runtime.exs).

**Cadence**: quarterly.

---

## 4. S3 partition

**Experiment**: revoke S3 VPC endpoint (or NAT egress to S3) during
steady upload traffic.

**Expected**: media uploads fail; chat continues to function (text
goes through). Health endpoint stays 200 (it doesn't probe S3).

**Failure modes / recovery**:

- If text messages start failing, something accidentally pulls S3
  on the hot path — investigate.

**Cadence**: yearly.

---

## 5. LiveKit task crash mid-call

**Experiment**: `aws ecs stop-task` against the livekit task while
a call is in progress.

**Expected**: connected participants get a `Disconnected` event
within ~10 s. Phase 11 client-side handling fires `endActive` →
`POST /api/v1/calls/:id/end` → call status becomes `:ended`. ECS
launches a fresh livekit task. Users can start a new call within ~30 s.

**Failure modes / recovery**:

- If `call:ended` doesn't broadcast (because the api has no way of
  knowing LiveKit died), users stay in the active state in the UI.
  Mitigation: the api's `Calls` row reconciliation job (deferred
  from Phase 11) should sweep stale active rows after 60 s.

**Cadence**: monthly once group calls go GA.

---

## After-action template

Every chaos run produces an entry in `docs/RUNBOOK.md`'s drill log:

```
| 2026-Q3-W2 | Chaos: random ECS kill | api auto-recovered in 28 s; 0.04% 5xx during gap | OK |
| 2026-Q3-W2 | Chaos: Redis partition | hammer fallback worked; auth refresh stayed under 800 ms p95 | OK |
```

If a drill **fails**, file an issue tagged `chaos-followup` and
add a note inline above (e.g. `requires retest after #1234`).
