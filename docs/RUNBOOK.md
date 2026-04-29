# Operational Runbook

Day-to-day procedures for running CPF Messenger in production. Per
BUILD_PLAN.md Phase 13, this document begins here and is updated as
the production setup matures.

## Contents

1. [On-call basics](#on-call-basics)
2. [Deploy a new version](#deploy-a-new-version)
3. [Rollback](#rollback)
4. [Database backups + restore](#database-backups--restore)
5. [Secret rotation](#secret-rotation)
6. [Common alarms — what to do](#common-alarms--what-to-do)
7. [Suspending a user / forcing logout](#suspending-a-user--forcing-logout)
8. [Scaling](#scaling)
9. [Disaster recovery](#disaster-recovery)
10. [Cost firefighting](#cost-firefighting)

---

## On-call basics

- All alarms route to the SNS topic `messaging-<env>-alarms` → email
  `var.alarm_email`. Add PagerDuty / Slack subscriptions in the AWS
  console or via Terraform.
- AWS CloudWatch dashboards are auto-created (Container Insights for
  the ECS cluster, Performance Insights for RDS).
- Service status URL: `https://api.<domain>/api/v1/health` returns
  `{"status":"ok"}`.
- Phoenix LiveDashboard is **not exposed publicly** in production.
  SSH-tunnel via Session Manager into a Fargate task or run the dev
  build locally pointed at the prod DB to inspect.

## Deploy a new version

1. CI builds and pushes the API image to ECR with two tags: the git
   SHA and `<env>-latest`.
2. Update `infra/terraform/envs/<env>.tfvars` with the new SHA-tagged
   image, or rely on the always-pinned `<env>-latest` tag (rolling
   deploy).
3. From CI:

   ```bash
   aws ecs update-service \
     --cluster messaging-production-cluster \
     --service messaging-production-api \
     --force-new-deployment
   ```

4. Watch ECS service events until both old tasks are drained:

   ```bash
   aws ecs describe-services \
     --cluster messaging-production-cluster \
     --services messaging-production-api \
     --query 'services[0].deployments'
   ```

5. Run any new migrations as a one-shot Fargate task (see "Run a
   migration" below).

### Run a migration

ECS task definition `messaging-<env>-api-migrate` (TODO: add to
Terraform — currently a manual variant of the api task with
`COMMAND=["bin/messaging", "eval", "Messaging.Release.migrate"]`).

```bash
aws ecs run-task \
  --cluster messaging-production-cluster \
  --task-definition messaging-production-api-migrate \
  --launch-type FARGATE \
  --network-configuration 'awsvpcConfiguration={subnets=[subnet-...],securityGroups=[sg-...]}'
```

Tail the CloudWatch log group `/ecs/messaging-production-api` for
output. Migrations are idempotent (Ecto.Migrator).

## Rollback

The API image is the only thing that varies between releases. To roll
back, retag the previous SHA as `<env>-latest` in ECR and force a new
deploy:

```bash
docker pull <account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:<previous-sha>
docker tag  <account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:<previous-sha> \
            <account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:production-latest
docker push <account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:production-latest

aws ecs update-service --cluster ... --service ... --force-new-deployment
```

**Database migrations are forward-only.** If a release added a
migration, rolling back the image alone may break the running app.
Either:

- write a compatible-back-and-forth migration ahead of time, OR
- revert the migration manually (rare; usually we patch forward).

## Database backups + restore

RDS automatic backups: every day at 03:00 UTC, 14-day retention.
Manual snapshots before risky migrations:

```bash
aws rds create-db-snapshot \
  --db-instance-identifier messaging-production-pg \
  --db-snapshot-identifier messaging-prod-pre-migration-$(date +%Y%m%d)
```

Restore from snapshot (creates a new instance — switch DNS / connection
string after):

```bash
aws rds restore-db-instance-from-db-snapshot \
  --db-instance-identifier messaging-production-pg-restored \
  --db-snapshot-identifier messaging-prod-pre-migration-20260101
```

Out-of-band logical backups via `scripts/backup-db.sh` (see). These
land in `s3://messaging-backups/` with KMS encryption + 30-day
lifecycle.

**Restore drill cadence: monthly.** Run `scripts/restore-test.sh` on
the staging cluster against a recent prod snapshot; verify row counts
on `users`, `messages`, `conversations`. Document drill date and
outcome at the bottom of this file.

## Secret rotation

| Secret                             | Cadence                                                   | How                                                                                                                                                                                                                                                                                                     |
| ---------------------------------- | --------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `messaging/<env>/guardian` (`key`) | Quarterly                                                 | Generate 128 hex chars (`openssl rand -hex 64`), `aws secretsmanager put-secret-value`, force-deploy ECS service. **All current sessions are invalidated** — accept the user-facing pain or run a 24-hour overlap with two valid keys (Guardian doesn't natively support — would need a small wrapper). |
| `messaging/<env>/rds` (`password`) | Yearly                                                    | Rotate via the [RDS-built-in rotation Lambda](https://docs.aws.amazon.com/secretsmanager/latest/userguide/rotating-secrets-rds.html); requires brief connection blip.                                                                                                                                   |
| `messaging/<env>/twilio`           | On compromise                                             | Generate a new auth token in Twilio console, update the secret, redeploy.                                                                                                                                                                                                                               |
| `messaging/<env>/livekit`          | Yearly                                                    | Generate a new key/secret pair, rotate without overlap requires forcing all in-flight calls to end. Plan for off-peak.                                                                                                                                                                                  |
| `messaging/<env>/apns`             | When the .p8 expires (no auto-expiry, but rotate yearly). | Apple developer portal → revoke → new key.                                                                                                                                                                                                                                                              |
| `messaging/<env>/fcm`              | Yearly                                                    | Firebase console → service accounts → generate new JSON.                                                                                                                                                                                                                                                |

After any rotation: trigger a `--force-new-deployment` so tasks pick
up the new value (they read at task start, not on the fly).

## Common alarms — what to do

### `messaging-<env>-rds-cpu-high`

- Check Performance Insights for slow queries.
- Most common culprit: a missing index on a hot path.
- Mitigate: scale up RDS instance (one-click in console; restart-free
  for vertical scale).

### `messaging-<env>-rds-storage-low`

- Storage auto-scales (gp3) up to the max. Confirm the limit is set
  high enough on the instance.
- Long-term: dead-data cleanup, partition `messages` by month.

### `messaging-<env>-alb-5xx-high`

- Tail `/ecs/messaging-<env>-api` for stack traces.
- If a single task is unhealthy, ECS will replace it; a flood is
  usually app code or a downstream outage.

### `messaging-<env>-redis-evictions`

- Hammer rate limiter or refresh-token revocation may be losing data.
- Bump Redis node size; or shorten TTLs to fit memory.

### Cost — budget at 80% / 100%

- See [Cost firefighting](#cost-firefighting).

## Suspending a user / forcing logout

Until an admin panel exists (Phase 14 trust + safety scope), use the
release shell:

```elixir
# Connect to a Fargate task: `aws ecs execute-command --interactive
# --cluster ... --task ... --container api --command /app/bin/messaging remote`

iex> u = Messaging.Repo.get_by!(Messaging.Accounts.User, phone_e164: "+14155552671")

# Revoke every active device + refresh token:
iex> Messaging.Devices.list_for_user(u) |> Enum.each(&Messaging.Devices.revoke(u, &1.id))

# Optionally hard-disable the user (no schema field for this yet —
# track in NOTES_FOR_HUMAN.md as a follow-up).
```

## Scaling

- **API tasks**: ECS service autoscaling tracks 60% CPU, 2-10 tasks.
  Hit by `RAISE_DESIRED_COUNT` if the autoscaler lags during a known
  spike (announce, stream, etc.).
- **RDS**: vertical scale first (instance class). Read replicas come
  next when the read-write split exists; the current schema is
  read-light.
- **Redis**: `cache.r7g.large` handles 50K ops/sec in our benchmarks.
  Cluster mode is a step-change to introduce — covered in Phase 13.
- **LiveKit**: one task handles ~250 concurrent video participants.
  Scale by raising `livekit` desired_count and pointing TURN/coturn
  at the multiple servers via region-aware config.

## Disaster recovery

Targets:

- **RPO ≤ 1h**: automatic RDS backups + 5-minute PITR window suffice.
- **RTO ≤ 4h**: restoring from snapshot in a fresh region + DNS
  failover takes ~2h hands-on.

Procedure (region-level outage):

1. From a fresh AWS account/region, point Terraform at
   `aws_region = "us-west-2"` (or chosen DR region) and re-apply.
2. Pre-restore the latest cross-region RDS snapshot copy (set up via
   `aws_db_instance.copy_tags_to_snapshot = true` + a CloudWatch
   Events rule that invokes the cross-region copy on each daily
   snapshot — TODO, not in current Terraform).
3. Wait for ALB health checks to pass.
4. Update Route53 alias records to the DR region.

DR drill cadence: yearly. Documented in this file at the bottom.

## Cost firefighting

When the budget alarm fires:

1. Open Cost Explorer → group by Service. Top suspects in order of
   typical share:
   - **NAT Gateway data** — one of the highest fixed costs. If NAT
     traffic is unexpectedly high, it's usually image pulls (ECR
     traffic) or S3 traffic (use VPC endpoints to avoid).
   - **Fargate** — runaway autoscaling. Lower the max in the
     scaling policy.
   - **RDS** — usually the second-largest line. Right-size it.
   - **Data egress to internet** — media downloads served straight
     from the API instead of CloudFront. Confirm presigned URLs go
     direct to S3.
2. Add VPC endpoints if missing:
   - `com.amazonaws.us-east-1.s3` (gateway, free)
   - `com.amazonaws.us-east-1.ecr.dkr` + `.api` (interface, $0.01/h)
   - `com.amazonaws.us-east-1.secretsmanager` (interface, $0.01/h)

---

## Drill log

| Date       | Drill              | Outcome               |
| ---------- | ------------------ | --------------------- |
| _none yet_ | _Phase 13 kickoff_ | _no live cluster yet_ |
