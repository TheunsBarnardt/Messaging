variable "name_prefix" { type = string }
variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "private_subnet_ids" { type = list(string) }
variable "domain" { type = string }
variable "acm_certificate_arn" { type = string }

variable "api_image" { type = string }
variable "api_desired_count" { type = number }

variable "s3_bucket_name" { type = string }
variable "s3_bucket_arn" { type = string }

variable "rds_endpoint" { type = string }
variable "rds_secret_arn" { type = string }
variable "redis_endpoint" { type = string }
variable "guardian_secret_arn" { type = string }
variable "twilio_secret_arn" { type = string }
variable "livekit_secret_arn" { type = string }
