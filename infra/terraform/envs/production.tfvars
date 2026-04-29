environment        = "production"
domain             = "example.com"
az_count           = 3
single_nat_gateway = false

rds_instance_class = "db.r7g.large"
rds_multi_az       = true
rds_storage_gb     = 200

redis_node_type     = "cache.r7g.large"
redis_replica_count = 2

api_desired_count          = 3
media_bucket_force_destroy = false

monthly_budget_usd = 2500
alarm_email        = "ops@example.com"

api_image = "<account>.dkr.ecr.us-east-1.amazonaws.com/messaging-api:prod-latest"
