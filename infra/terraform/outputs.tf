output "api_url" {
  value       = "https://${local.api_subdomain}"
  description = "Public REST/WS endpoint."
}

output "app_url" {
  value       = "https://${local.app_subdomain}"
  description = "Public web client URL."
}

output "media_bucket" {
  value = module.s3.bucket_name
}

output "rds_endpoint" {
  value     = module.rds.endpoint
  sensitive = true
}

output "redis_endpoint" {
  value     = module.elasticache.primary_endpoint
  sensitive = true
}

output "secrets" {
  value = {
    rds       = module.secrets.rds_master_password_arn
    guardian  = module.secrets.guardian_secret_arn
    twilio    = module.secrets.twilio_secret_arn
    livekit   = module.secrets.livekit_secret_arn
  }
  description = "Populate these out-of-band before the app can boot."
}
