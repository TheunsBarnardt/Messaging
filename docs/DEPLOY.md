# Deploy Guide

How to push a new release to a clean AWS account, end-to-end.

## Pre-flight (one time per account)

1. Create the Terraform state bucket + lock table:

   ```bash
   aws s3api create-bucket --bucket cpf-tf-state --region us-east-1
   aws s3api put-bucket-versioning --bucket cpf-tf-state \
     --versioning-configuration Status=Enabled
   aws s3api put-bucket-encryption --bucket cpf-tf-state \
     --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

   aws dynamodb create-table \
     --table-name terraform-locks \
     --attribute-definitions AttributeName=LockID,AttributeType=S \
     --key-schema AttributeName=LockID,KeyType=HASH \
     --billing-mode PAY_PER_REQUEST
   ```

2. Create an ECR repository for the API image:

   ```bash
   aws ecr create-repository --repository-name messaging-api
   ```

3. Buy / transfer a domain into Route53 and create a hosted zone for it.

4. Configure your CI's IAM role with permissions to:
   - read+write the TF state bucket
   - write to the DynamoDB lock table
   - push images to ECR
   - perform `ecs:UpdateService` + `ecs:RunTask`
   - `secretsmanager:GetSecretValue` (for migration tasks)

## Build the API image

```bash
cd apps/api
docker build -t messaging-api:$(git rev-parse --short HEAD) -f Dockerfile .
docker tag messaging-api:$(git rev-parse --short HEAD) \
  <account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:production-$(git rev-parse --short HEAD)
aws ecr get-login-password | docker login --username AWS \
  --password-stdin <account>.dkr.ecr.us-east-1.amazonaws.com
docker push <account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:production-$(git rev-parse --short HEAD)
```

The Dockerfile produces a release-mode artifact via `MIX_ENV=prod
mix release`. (Dockerfile lives in `apps/api/Dockerfile` — written out
in a follow-up commit; see PHASE_13_SUMMARY.md.)

## First Terraform apply

```bash
cd infra/terraform
cp backend.tf.example backend.tf       # edit bucket/table names
terraform init
terraform workspace new staging
terraform plan  -var-file=envs/staging.tfvars
terraform apply -var-file=envs/staging.tfvars
```

This creates:

- VPC + subnets + NAT
- Empty Secrets Manager structure
- RDS (will fail on first apply: no master password yet)

After the **first failure**, populate the master password:

```bash
RDS_PASS=$(openssl rand -base64 32 | tr -d '/+=' | cut -c1-30)
aws secretsmanager put-secret-value \
  --secret-id messaging-staging/rds \
  --secret-string "{\"password\":\"$RDS_PASS\"}"
```

Re-run `terraform apply` — RDS will pick up the secret and finish.

Then populate the rest:

```bash
GUARDIAN_KEY=$(openssl rand -hex 64)
aws secretsmanager put-secret-value \
  --secret-id messaging-staging/guardian \
  --secret-string "{\"key\":\"$GUARDIAN_KEY\"}"

aws secretsmanager put-secret-value \
  --secret-id messaging-staging/twilio \
  --secret-string '{"account_sid":"AC...","auth_token":"...","from_number":"+1..."}'

aws secretsmanager put-secret-value \
  --secret-id messaging-staging/livekit \
  --secret-string "{\"api_key\":\"$(openssl rand -hex 8)\",\"api_secret\":\"$(openssl rand -hex 32)\"}"
```

Optional but recommended:

- `messaging-staging/apns` — `{"key_p8":"...", "key_id":"...", "team_id":"..."}`
- `messaging-staging/fcm` — `{"service_account_json":"<full json>"}`

## Migrate the database

First-time migration (tables don't exist yet):

```bash
aws ecs run-task \
  --cluster messaging-staging-cluster \
  --task-definition messaging-staging-api-migrate \
  --launch-type FARGATE \
  --network-configuration 'awsvpcConfiguration={subnets=["subnet-..."],securityGroups=["sg-..."]}'
```

Watch logs:

```bash
aws logs tail /ecs/messaging-staging-api --follow
```

## Sanity test

```bash
curl https://api.staging.example.com/api/v1/health
# {"status":"ok"}

curl -X POST https://api.staging.example.com/api/v1/auth/request_otp \
  -H 'Content-Type: application/json' \
  -d '{"phone":"+14155552671"}'
```

## Web client

The Next.js client is intended for separate hosting (Vercel /
Cloudflare Pages / Amplify). Set the env vars:

```
NEXT_PUBLIC_API_URL=https://api.staging.example.com
NEXT_PUBLIC_WS_URL=wss://api.staging.example.com/socket
NEXT_PUBLIC_VAPID_PUBLIC_KEY=<your-vapid-public-key>
```

CNAME `app.staging.example.com` → your Vercel project. (Or extend the
Terraform `cloudfront` module to self-host.)

## Mobile builds

- iOS: Xcode + an Apple Developer Program account. Set
  `EXPO_PUBLIC_API_URL` + `EXPO_PUBLIC_WS_URL` in the EAS profile.
- Android: `pnpm exec eas build --platform android --profile preview`.

EAS profiles for staging/production live in `apps/mobile/eas.json`
(TODO — not yet in repo).
