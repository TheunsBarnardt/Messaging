# Terraform — CPF Messenger Production Infrastructure

This directory provisions the production runtime on AWS. The architecture
is the one BUILD_PLAN.md Phase 13 spells out:

```
                       Route53 + ACM
                            │
                       CloudFront (apps/web)
                            │
                       ALB (apps/api Phoenix)
                            │
              ┌─────────────┴─────────────┐
              │                           │
        ECS Fargate                  ECS Fargate
        (api/Phoenix)                (livekit-server)
              │                           │
   ┌──────────┼──────────┐                 │
   │          │          │                 │
  RDS    ElastiCache    S3              coturn (TURN)
 (Pg 16)   (Redis 7) (media bucket)        │
                                       (separate ASG / Fargate)
```

Secrets live in **AWS Secrets Manager**; Terraform writes the structure,
real values are populated out-of-band (or via your CI). No secrets are
committed.

## Layout

```
infra/terraform/
  README.md            ← you are here
  versions.tf          provider + Terraform version pins
  variables.tf         shared inputs
  outputs.tf           wiring summary
  main.tf              wires the modules below
  backend.tf.example   remote-state config template (rename + fill in)
  envs/
    staging.tfvars     non-secret per-env overrides
    production.tfvars  non-secret per-env overrides
  modules/
    vpc/               VPC, subnets (3 AZ), NAT, route tables
    rds/               Postgres 16 multi-AZ
    elasticache/       Redis 7 cluster mode disabled, 1 primary + 2 replicas
    s3/                Media bucket + lifecycle policy + bucket policy
    secrets/           Secret manager structure (no values)
    ecs/               ECS cluster + task defs + ALB + target groups
    cloudfront/        CDN for apps/web (Next.js static export or origin)
    livekit/           SFU task definition + ALB + UDP NLB for media
    monitoring/        CloudWatch alarms + budget alerts
```

## Prerequisites

- Terraform 1.7+
- AWS CLI configured, or `AWS_*` env vars present
- An S3 bucket for remote state (one per AWS account is fine; partitioned
  by `key = "messaging/<env>/terraform.tfstate"`)
- A DynamoDB lock table (any region; we use `terraform-locks`)

## First-time setup

1. Copy the backend template:

   ```bash
   cp backend.tf.example backend.tf
   ```

   Edit it with your real bucket / table names.

2. Initialize and select an environment workspace:

   ```bash
   terraform init
   terraform workspace new staging      # or: select staging
   ```

3. Plan + apply with the env file:

   ```bash
   terraform plan   -var-file=envs/staging.tfvars
   terraform apply  -var-file=envs/staging.tfvars
   ```

4. After the first apply, populate the secret values via AWS console or:

   ```bash
   aws secretsmanager put-secret-value \
     --secret-id messaging/staging/guardian \
     --secret-string '{"key":"<128-char-random>"}'
   ```

   See `docs/RUNBOOK.md` for the full list of secrets and how to rotate them.

## Cost ballpark (staging, idle)

| Component        | $/mo  | Notes                                          |
| ---------------- | ----- | ---------------------------------------------- |
| RDS db.t4g.small | ~$30  | Multi-AZ doubles it; staging usually single-AZ |
| ElastiCache t4g  | ~$15  | One node                                       |
| ECS Fargate (2x) | ~$30  | api + livekit, 0.5 vCPU / 1 GB each            |
| ALB              | ~$20  | Per LB                                         |
| NAT Gateway      | ~$35  | One per AZ; collapse to 1 in staging           |
| Data transfer    | ~$10  | Idle                                           |
| **Total**        | ~$140 | Up sharply under load (Fargate + data egress)  |

Production is at minimum 3-4x that before any traffic.

## What this Terraform does NOT manage

- The MinIO / Twilio / Apple-developer accounts (out of scope of AWS).
- DNS records that aren't on Route53.
- Any data — there are no `aws_db_instance.replica` data migrations here;
  see `docs/migrations/postgres-to-scylla.md` for the database-migration
  plan when ScyllaDB enters the picture.
- LiveKit media TURN servers — `coturn` is its own ASG declared in
  `modules/livekit/turn.tf` but listed there because of bandwidth/topology
  considerations. We document but don't fully automate this server class.
