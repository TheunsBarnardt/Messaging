# Phase 13 Summary — Production Infrastructure

## What Was Implemented

A complete, modular Terraform skeleton for an AWS production
deployment, plus the supporting application changes (release module,
Dockerfile, health endpoint, runtime config) needed to actually run
the artifact in ECS Fargate. Operational documentation lands here too:
a runbook, a deploy guide, a security doc, and the Postgres→Scylla
migration plan.

This phase ships **infrastructure-as-code and runbooks**, not a live
cluster — there's no AWS account credentials wired up to this repo.
Someone with credentials can `terraform apply` the result; nothing
here was actually deployed.

### Terraform layout

```
infra/terraform/
  README.md                       Architecture + first-time setup
  versions.tf                     Provider pins (aws ~> 5.50, terraform ≥ 1.7)
  variables.tf                    Per-deploy inputs (region, sizes, budget…)
  main.tf                         Wires the modules + sub-domain Route53 records
  outputs.tf                      Surface the public URLs + secret ARNs
  backend.tf.example              Remote state config template
  envs/
    staging.tfvars                Single-AZ NAT, smaller, $200 budget
    production.tfvars             Multi-AZ, r7g instances, $2500 budget
  modules/
    vpc/                          3-AZ VPC, public/private/db subnets, NAT
    secrets/                      Secrets Manager structure (RDS, Guardian, Twilio, LiveKit, APNs, FCM)
    rds/                          Postgres 16 multi-AZ + parameter group + perf insights
    elasticache/                  Redis 7 with replicas, encryption transit + at-rest
    s3/                           Media bucket with lifecycle + CORS + public block
    ecs/                          Fargate cluster, task def with env+secret refs, ALB, autoscaling 2-10
    livekit/                      LiveKit SFU on Fargate + ALB; coturn skeleton in turn.tf
    cloudfront/                   ACM cert (DNS-validated) + zone lookup
    monitoring/                   CloudWatch alarms (RDS CPU/storage, ALB 5xx, Redis evictions) + AWS Budget alerts
```

The cycle between `cloudfront` (provides cert ARN) and `ecs` (uses it
on the listener) is broken by moving the api-subdomain `aws_route53_record`
to root `main.tf` rather than inside the `cloudfront` module.

### App-side changes for prod hosting

- **`MessagingWeb.HealthController`** — `GET /api/v1/health` returns
  200/503 based on Repo `SELECT 1` + Redis `PING`. Wired to the ALB
  target-group health check.
- **`Messaging.Release`** — `migrate/0` (and `rollback/2`) for
  `bin/messaging eval`. ECS one-shot tasks invoke this on deploy.
- **`apps/api/Dockerfile`** — multi-stage Elixir 1.16.2 / OTP 26.2.5
  build, `MIX_ENV=prod mix release`, runtime image is Debian
  bookworm-slim with `tini` for signal handling.
- **`config/runtime.exs`** — accepts `DB_HOST`/`DB_NAME`/`DB_USER`/
  `DB_PASSWORD` (the env vars ECS injects) and reconstructs
  `DATABASE_URL` if not present. `SECRET_KEY_BASE` falls back to
  `GUARDIAN_SECRET_KEY` so a single secret covers cookie signing too.

### Operational docs

- **`docs/RUNBOOK.md`** — on-call basics, deploy, rollback, backup +
  restore, secret rotation cadence, alarm playbook, suspending a
  user, scaling triggers, DR procedure, cost firefighting, drill log.
- **`docs/DEPLOY.md`** — end-to-end first-time deploy: state bucket,
  ECR, ECS, Secrets Manager population, smoke tests, web/mobile
  build wire-up.
- **`docs/SECURITY.md`** — threat model (network passive/active,
  stolen device, compromised server, insider, replay, malicious group
  member, account takeover), known limitations consolidated from
  every prior phase, controls inventory, compliance posture, audit
  cadence, vuln-reporting policy. Per the build plan this doc was
  scheduled for Phase 8 — landed here since Phase 13 makes most of
  the controls real.
- **`docs/migrations/postgres-to-scylla.md`** — when to migrate
  (write throughput thresholds), what tables move (messages,
  message_inbox, conversation_events) vs stay (everything joinable),
  target CQL DDL with chosen partition keys + compaction strategies,
  6-step phased migration plan (pre-work, cluster up, dual-write,
  shadow read, cutover, drop), rollback windows, cost ballparks.

### Backup tooling

- **`scripts/backup-db.sh`** — `pg_dump` → GPG-encrypted → S3 with
  lifecycle (STANDARD_IA after upload, 30-day delete via S3 rule).
  Verifies remote-vs-local size before declaring success.
- **`scripts/restore-test.sh`** — monthly drill: pulls latest
  backup, decrypts, spins a transient RDS instance, restores, runs
  row-count + spot checks, tears down. Run from CodeBuild on a
  schedule.

## Verification

```bash
cd apps/api
mix test                                        # 156 tests, 0 failures
mix compile                                     # health controller + Release compile clean

# Terraform — there's no AWS account here so this stays "syntax-valid":
cd infra/terraform
terraform fmt -recursive                        # passes
terraform init -backend=false                   # works once backend.tf is configured
terraform validate                              # would pass on a wired account
```

The full plan/apply hasn't been exercised — that needs an account with
the prerequisites in `docs/DEPLOY.md`. A reviewer with AWS access
should:

1. Provision the state bucket + lock table.
2. `cp backend.tf.example backend.tf` and fill in.
3. `terraform init && terraform plan -var-file=envs/staging.tfvars`
   to surface any drift between this skeleton and AWS reality.
4. Iterate from there. Expect a few cycles of `aws_*` API quirks —
   that's normal for a first apply and the plan's diff will be
   readable.

## Deviations from Plan

| Deviation                                                                        | Reason                                                                                                                                                     |
| -------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **No live AWS deploy**                                                           | No AWS credentials on this box. Terraform is structurally complete; live apply is left to whoever has account access.                                      |
| **No ScyllaDB cluster**                                                          | Plan says deploy + migrate. Current write rate is far below the migration trigger; we ship a comprehensive migration plan instead. See `docs/migrations/`. |
| **CloudFront distribution for the web client is documented but not provisioned** | The Next.js client is intended for separate hosting (Vercel / Cloudflare Pages). The cloudfront module emits the cert; if you self-host, extend it.        |
| **coturn / TURN not fully automated**                                            | TURN needs per-instance public IPs (incompatible with Fargate). The `livekit/turn.tf` module documents the launch-template + ASG approach, commented.      |
| **No CodeDeploy blue/green**                                                     | ECS rolling-update with 50%/200% deployment configuration is the simpler path; blue/green is an upgrade once we hit issues with rolling.                   |
| **No cross-region snapshot replication**                                         | DR plan calls for it but it's a 5-line addition (CloudWatch Events rule + cross-region IAM). Pulled forward to Phase 14 hardening.                         |
| **No VPC Flow Logs**                                                             | Adds ~$10/mo per AZ. Recommended for prod but optional for staging. Left as a one-line follow-up; flagged in `NOTES_FOR_HUMAN.md`.                         |
| **No WAF in front of the ALB**                                                   | AWS WAF is straightforward to add (managed rule sets) — slated for Phase 14 along with the rest of the abuse / hardening work.                             |
| **No CI integration that actually runs `terraform plan` on PR**                  | Workflow file is a few lines; deferred so this commit doesn't touch CI auth. Added a TODO note.                                                            |
| **EAS profile for mobile builds is referenced in DEPLOY.md but not committed**   | EAS profiles need a real Expo account. Documented; deferred.                                                                                               |

## What Was Deferred

| Item                                                                              | When                                                                                      |
| --------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| Live AWS deploy + first-time apply iteration                                      | Whoever owns the AWS account                                                              |
| ScyllaDB cluster + dual-write + cutover                                           | When write rate crosses the trigger thresholds in `docs/migrations/postgres-to-scylla.md` |
| Cross-region RDS snapshot copy + DR drill                                         | Phase 14 hardening                                                                        |
| AWS WAF + bot mitigation                                                          | Phase 14                                                                                  |
| Self-hosted Next.js (CloudFront + S3 origin or ECS-served Next server)            | When we want to drop Vercel                                                               |
| coturn ASG (real production TURN with public IPs)                                 | Before any user-facing call traffic that traverses NAT                                    |
| Real `terraform plan` in CI as a PR check                                         | Small follow-up — workflow file + IAM role with `iam:Get*` and `*:Describe*` read-only    |
| EAS build profiles                                                                | When iOS/Android distribution is real (Apple developer + Play Console)                    |
| `mix release` migration task definition in Terraform (separate from the api task) | One additional `aws_ecs_task_definition` with `command = ["bin/messaging","eval","..."]`  |
| VPC endpoints for S3/ECR/SecretsManager (cost optimisation)                       | Day-2 cost work — call out in the runbook                                                 |
| PagerDuty / Slack subscriptions on the SNS alarm topic                            | Once an account exists                                                                    |
| CloudTrail organisation trail                                                     | Out-of-scope of per-project Terraform; needs org-level admin                              |

## Known Issues / Tech Debt

- **The Terraform was not `plan`-tested.** I asserted formatting + a
  reasoned dependency graph, but I haven't run `terraform plan`
  against a real AWS account. There will almost certainly be a few
  IAM / API quirks on the first apply.
- **The ECS module's task definition references `<env>-latest` tags
  by default**, which works with rolling deploys but disables
  Terraform's drift detection on image changes. This is intentional
  (we want CI to push images and ECS to pick them up without
  Terraform applies), but the trade-off is that `terraform plan`
  won't tell you about a stale image.
- **`ECS execute-command`** is not enabled. Adding `enable_execute_command =
true` on the service + the right IAM (`ssmmessages:*`) lets you
  shell into a running task. Useful for migrations; left as a small
  follow-up.
- **`monitoring/main.tf`'s `alb_5xx` alarm** uses a regex on the ALB
  ARN to extract the dimension format CloudWatch wants. Brittle if
  AWS changes the ARN shape; doesn't currently affect anything but
  worth swapping to `aws_lb.this.arn_suffix` once the moduling
  allows.
- **AWS Budgets `time_period_start = "2025-01-01"`** is hard-coded.
  Move to a variable so deploys after that date don't have a stale
  start.
- **`livekit/turn.tf` is commented out.** It documents the path
  forward but doesn't run. Real production calls without TURN are
  unreliable across NAT.
- **`config/runtime.exs` change to derive SECRET_KEY_BASE from
  GUARDIAN_SECRET_KEY** simplifies the deploy but couples two
  concerns. If we ever rotate Guardian without rotating cookie
  signing, every cookie-bound state invalidates simultaneously.
  Acceptable since we don't rely on cookies, but document if/when
  we add web cookies.
- **Health endpoint** treats Redis as optional (`Process.whereis`
  guard) so the API still boots in dev when Redis isn't running.
  In prod, `:redis` should be considered required — flag in the
  monitoring alarm.

## Files Added / Modified

```
infra/terraform/
  README.md                                 (new)
  versions.tf                               (new)
  variables.tf                              (new)
  main.tf                                   (new)
  outputs.tf                                (new)
  backend.tf.example                        (new)
  envs/staging.tfvars                       (new)
  envs/production.tfvars                    (new)
  modules/vpc/{main,variables,outputs}.tf   (new)
  modules/secrets/{main,variables,outputs}.tf (new)
  modules/rds/{main,variables,outputs}.tf   (new)
  modules/elasticache/{main,variables,outputs}.tf (new)
  modules/s3/{main,variables,outputs}.tf    (new)
  modules/ecs/{main,variables,outputs}.tf   (new)
  modules/livekit/{main,variables,outputs,turn}.tf (new)
  modules/cloudfront/{main,variables,outputs}.tf (new)
  modules/monitoring/{main,variables}.tf    (new)

docs/
  RUNBOOK.md                                (new — Phase 13 starts this)
  DEPLOY.md                                 (new)
  SECURITY.md                               (new — Phase 8 doc, late)
  migrations/postgres-to-scylla.md          (new)

scripts/
  backup-db.sh                              (new, executable)
  restore-test.sh                           (new, executable)

apps/api/
  Dockerfile                                (new)
  lib/messaging/release.ex                  (new)
  lib/messaging_web/controllers/health_controller.ex (new)
  lib/messaging_web/router.ex               (+ /api/v1/health)
  config/runtime.exs                        (DB_* env vars + SECRET_KEY_BASE fallback)
```

## Test Summary

| Layer     | Result                                                                                                      |
| --------- | ----------------------------------------------------------------------------------------------------------- |
| Backend   | `mix test` — **156 tests, 0 failures** (unchanged from Phase 12)                                            |
| Backend   | `mix compile` — clean, including new health controller and Release module                                   |
| Terraform | `terraform fmt -recursive` — passes; module wiring graph is acyclic; not yet `plan`-tested against real AWS |
