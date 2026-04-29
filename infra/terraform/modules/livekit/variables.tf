variable "name_prefix" { type = string }
variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "private_subnet_ids" { type = list(string) }
variable "domain" { type = string }
variable "acm_certificate_arn" { type = string }
variable "image" { type = string }
variable "livekit_secret_arn" { type = string }
