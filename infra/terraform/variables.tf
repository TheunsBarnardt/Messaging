variable "aws_region" {
  description = "AWS region. ScyllaDB and LiveKit colocation is the deciding factor."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Logical environment — staging, production, etc. Used for naming + tagging."
  type        = string
  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production"
  }
}

variable "domain" {
  description = "Apex domain. apps/api will live at api.<domain>, web at app.<domain>."
  type        = string
}

variable "vpc_cidr" {
  description = "Top-level VPC CIDR. Subnets are carved from /20 each."
  type        = string
  default     = "10.0.0.0/16"
}

variable "az_count" {
  description = "Number of availability zones to span. 3 for prod, 2 for staging."
  type        = number
  default     = 3
}

variable "single_nat_gateway" {
  description = "Use one NAT for cost. False in prod (one per AZ for HA)."
  type        = bool
  default     = false
}

variable "rds_instance_class" {
  type    = string
  default = "db.t4g.small"
}

variable "rds_storage_gb" {
  type    = number
  default = 50
}

variable "rds_multi_az" {
  type    = bool
  default = true
}

variable "redis_node_type" {
  type    = string
  default = "cache.t4g.small"
}

variable "redis_replica_count" {
  type    = number
  default = 1
}

variable "api_image" {
  description = "Full ECR URI of the apps/api container (incl. tag)."
  type        = string
}

variable "api_desired_count" {
  type    = number
  default = 2
}

variable "livekit_image" {
  type    = string
  default = "livekit/livekit-server:v1.7.2"
}

variable "media_bucket_force_destroy" {
  description = "If true, emptying the bucket on destroy is allowed. Disable in prod."
  type        = bool
  default     = false
}

variable "alarm_email" {
  description = "SNS subscription email for CloudWatch alarms + cost alerts."
  type        = string
}

variable "monthly_budget_usd" {
  description = "AWS Budget cap. Email at 80% / 100%."
  type        = number
  default     = 1000
}
