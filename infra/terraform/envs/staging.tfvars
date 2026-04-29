# Staging — single-AZ NAT, smaller instances, lower budget alarm.
environment        = "staging"
domain             = "staging.example.com"
az_count           = 2
single_nat_gateway = true

rds_instance_class = "db.t4g.small"
rds_multi_az       = false
rds_storage_gb     = 30

redis_node_type     = "cache.t4g.small"
redis_replica_count = 0

api_desired_count          = 1
media_bucket_force_destroy = true

monthly_budget_usd = 200
alarm_email        = "ops@example.com"

# Pin to a specific tag in CI; the workflow rewrites this file before plan.
api_image = "<account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:staging-latest"
