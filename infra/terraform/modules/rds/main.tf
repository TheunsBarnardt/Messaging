# Postgres 16 — multi-AZ in prod, single-AZ in staging.
#
# - Subnet group spans the database subnets (no internet egress).
# - Storage encrypted at rest with AWS-managed KMS.
# - Backups: 14 days retained, daily automatic snapshot.
# - Performance Insights enabled for query introspection.

resource "aws_db_subnet_group" "this" {
  name       = "${var.name_prefix}-rds"
  subnet_ids = var.private_subnet_ids
}

resource "aws_security_group" "this" {
  name        = "${var.name_prefix}-rds"
  description = "Postgres — only the api SG"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [var.app_security_group]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Pull the master password from Secrets Manager. The secret JSON must
# contain {"password": "..."}.
data "aws_secretsmanager_secret_version" "rds" {
  secret_id = var.master_password_arn
}

locals {
  rds_password = jsondecode(data.aws_secretsmanager_secret_version.rds.secret_string)["password"]
}

resource "aws_db_parameter_group" "this" {
  name   = "${var.name_prefix}-pg16"
  family = "postgres16"

  parameter {
    name  = "log_min_duration_statement"
    value = "500"
  }

  parameter {
    name  = "log_connections"
    value = "1"
  }
}

resource "aws_db_instance" "this" {
  identifier             = "${var.name_prefix}-pg"
  engine                 = "postgres"
  engine_version         = "16.3"
  instance_class         = var.instance_class
  allocated_storage      = var.allocated_storage
  storage_type           = "gp3"
  storage_encrypted      = true

  db_name                = "messaging"
  username               = "messaging"
  password               = local.rds_password
  parameter_group_name   = aws_db_parameter_group.this.name
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.this.id]

  multi_az                    = var.multi_az
  backup_retention_period     = 14
  backup_window               = "03:00-04:00"
  maintenance_window          = "sun:04:00-sun:05:00"
  deletion_protection         = true
  skip_final_snapshot         = false
  final_snapshot_identifier   = "${var.name_prefix}-final-${formatdate("YYYYMMDDHHmmss", timestamp())}"
  performance_insights_enabled = true
  performance_insights_retention_period = 7
  enabled_cloudwatch_logs_exports = ["postgresql"]
  apply_immediately            = false

  lifecycle {
    ignore_changes = [final_snapshot_identifier, password]
  }
}
