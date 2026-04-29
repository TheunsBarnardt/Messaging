# Wires the per-component modules. Each module is intentionally small;
# review module READMEs for what each one does.

locals {
  name_prefix = "messaging-${var.environment}"
  api_subdomain = "api.${var.domain}"
  app_subdomain = "app.${var.domain}"
  livekit_subdomain = "media.${var.domain}"
}

module "vpc" {
  source = "./modules/vpc"

  name_prefix       = local.name_prefix
  cidr              = var.vpc_cidr
  az_count          = var.az_count
  single_nat_gateway = var.single_nat_gateway
}

module "secrets" {
  source = "./modules/secrets"

  name_prefix = local.name_prefix
}

module "rds" {
  source = "./modules/rds"

  name_prefix         = local.name_prefix
  vpc_id              = module.vpc.vpc_id
  private_subnet_ids  = module.vpc.private_subnet_ids
  app_security_group  = module.ecs.api_sg_id
  instance_class      = var.rds_instance_class
  allocated_storage   = var.rds_storage_gb
  multi_az            = var.rds_multi_az
  master_password_arn = module.secrets.rds_master_password_arn
}

module "elasticache" {
  source = "./modules/elasticache"

  name_prefix        = local.name_prefix
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids
  app_security_group = module.ecs.api_sg_id
  node_type          = var.redis_node_type
  replica_count      = var.redis_replica_count
}

module "s3" {
  source = "./modules/s3"

  name_prefix    = local.name_prefix
  force_destroy  = var.media_bucket_force_destroy
  cors_origins   = ["https://${local.app_subdomain}", "https://${local.api_subdomain}"]
}

module "ecs" {
  source = "./modules/ecs"

  name_prefix         = local.name_prefix
  vpc_id              = module.vpc.vpc_id
  public_subnet_ids   = module.vpc.public_subnet_ids
  private_subnet_ids  = module.vpc.private_subnet_ids
  domain              = local.api_subdomain
  acm_certificate_arn = module.cloudfront.acm_certificate_arn
  api_image           = var.api_image
  api_desired_count   = var.api_desired_count
  s3_bucket_name      = module.s3.bucket_name
  s3_bucket_arn       = module.s3.bucket_arn
  rds_endpoint        = module.rds.endpoint
  rds_secret_arn      = module.secrets.rds_master_password_arn
  redis_endpoint      = module.elasticache.primary_endpoint
  guardian_secret_arn = module.secrets.guardian_secret_arn
  twilio_secret_arn   = module.secrets.twilio_secret_arn
  livekit_secret_arn  = module.secrets.livekit_secret_arn
}

module "livekit" {
  source = "./modules/livekit"

  name_prefix         = local.name_prefix
  vpc_id              = module.vpc.vpc_id
  public_subnet_ids   = module.vpc.public_subnet_ids
  private_subnet_ids  = module.vpc.private_subnet_ids
  domain              = local.livekit_subdomain
  acm_certificate_arn = module.cloudfront.acm_certificate_arn
  image               = var.livekit_image
  livekit_secret_arn  = module.secrets.livekit_secret_arn
}

module "cloudfront" {
  source = "./modules/cloudfront"

  name_prefix       = local.name_prefix
  domain            = var.domain
  app_subdomain     = local.app_subdomain
  api_subdomain     = local.api_subdomain
  livekit_subdomain = local.livekit_subdomain
}

# DNS records pointing subdomains at the ALBs. Declared at the root
# (rather than inside cloudfront/ecs/livekit modules) to avoid the
# cycle: ecs needs the cert ARN; cloudfront would need the ALB DNS.
resource "aws_route53_record" "api" {
  zone_id = module.cloudfront.route53_zone_id
  name    = local.api_subdomain
  type    = "CNAME"
  ttl     = 60
  records = [module.ecs.alb_dns_name]
}

resource "aws_route53_record" "livekit" {
  zone_id = module.cloudfront.route53_zone_id
  name    = local.livekit_subdomain
  type    = "CNAME"
  ttl     = 60
  records = [module.livekit.alb_dns_name]
}

module "monitoring" {
  source = "./modules/monitoring"

  name_prefix         = local.name_prefix
  alarm_email         = var.alarm_email
  monthly_budget_usd  = var.monthly_budget_usd
  rds_instance_id     = module.rds.instance_id
  redis_replication_id = module.elasticache.replication_group_id
  api_alb_arn         = module.ecs.alb_arn
}
