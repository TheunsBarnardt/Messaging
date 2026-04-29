# Load Testing

## What's here

- `messaging.js` — k6 load script. Runs the OTP → socket-join → idle
  scenario against the prod API.

## Single-host run

```bash
k6 run \
  -e BASE_URL=https://api.staging.example.com \
  -e WS_URL=wss://api.staging.example.com/socket \
  -e USERS=10000 \
  infra/loadtest/messaging.js
```

A single c7gn.4xlarge can hold ~30K open WebSockets at our heartbeat
interval before the kernel/ulimit pinches. Beyond that, distribute.

## Distributed run for the 100K target

Two practical paths:

### k6 Cloud

```bash
k6 cloud -e USERS=100000 infra/loadtest/messaging.js
```

Pricing kicks in beyond the free tier (~$50 for a 100K-VU run).

### Self-managed agents

1. Provision 5× c7gn.4xlarge in the same region as the API.
2. On each agent, install k6 and run with `USERS=20000`.
3. Aggregate the JSON output via `--out json=results.json`,
   merge with `jq`, render in Grafana.

Cost: ~$10/h × 5 instances × 1h = $50; comparable to k6 Cloud but
gives full control of the infra.

## What "pass" looks like

Per the Phase 14 thresholds in the script:

- `http_req_duration{kind:auth}` p95 < 1000 ms (OTP path is heavier
  than the steady state)
- `http_req_duration{kind:api}` p95 < 300 ms
- `ws_connecting` p95 < 1500 ms
- ≥ 99% of checks pass

If thresholds breach, the natural levers are:

- ECS autoscaling max raised from 10 to 30 (in `ecs/main.tf`)
- RDS instance class bumped to `db.r7g.xlarge`
- Phoenix Endpoint pool size + Bandit acceptors tuned

## Pre-flight checklist

1. **Test phone seed** — the verify path uses code `111111` for
   numbers in the `+14155555xxx` band. Add this dev seed via a
   feature flag (`config :messaging, :dev_otp_code, "111111"`) before
   running. **NEVER enable this in production** — staging only.
2. **Hammer rate limit** — bump or disable the `otp:request` /
   `otp:verify` buckets in staging during the run, or the test stalls
   at OTP step. Recommended: `config :hammer, :backend, ...
limit: 1_000_000` in `runtime.exs` when `LOADTEST=true`.
3. **MinIO / RDS / Redis** — make sure they're sized to absorb the
   spike. Watch RDS storage IOPS and Redis memory in the Grafana
   dashboard while the test runs.
4. **CloudWatch dashboards** — put them on a wall before starting.

## Status

The script is committed but has not been executed end-to-end against
a real cluster — same blocker as Phase 13's Terraform (no AWS
credentials). The thresholds are educated targets, not measured
SLOs; refine after the first real run.
