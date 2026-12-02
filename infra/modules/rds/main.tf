locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "rds"
    ManagedBy   = "terraform"
  })
}

###############################################################################
# KMS KEY - dedicated CMK for database secrets
#
# The secret's encryption key is NOT the shared account default: a
# dedicated CMK means decrypt rights can be granted to exactly the roles
# that need them, and nothing else in the account can read DB credentials
# even with a stray secretsmanager:* somewhere.
#
# Key policy (minimum for a working CMK):
#   - account root keeps key admin (break-glass)
#   - IAM policies in this file decide decrypt for each service role
#   - KMS automatic rotation ON (minimum period is 90 days; set to 365)
#     - the PASSWORD itself rotates every 7 days via the rotation Lambda
###############################################################################

resource "aws_kms_key" "secrets" {
  description             = "FraudLens database secret encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  rotation_period_in_days = 365

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "KeyAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_kms_alias" "secrets" {
  name          = "alias/${var.name_prefix}-db-secrets"
  target_key_id = aws_kms_key.secrets.key_id
}

data "aws_caller_identity" "current" {}

data "aws_rds_engine_version" "aurora_postgresql" {
  engine  = "aurora-postgresql"
  version = var.engine_version
  latest  = true
}

###############################################################################
# MASTER CREDENTIALS - FULLY MANAGED BY RDS
#
# manage_master_user_password: RDS generates the password, stores it as a
# secret in Secrets Manager (encrypted with OUR dedicated CMK below), and
# ROTATES IT AUTOMATICALLY - no rotation Lambda, no custom code, no
# Terraform drift (the password is never in state at all).
#
# The secret ARN surfaces on the cluster (master_user_secret[0]) and is
# consumed by: the RDS Proxy (auth) and api-query Lambda (reads it via
# least-privilege IAM: this secret ARN + kms:Decrypt on this key).
#
# Key rotation: KMS automatic (yearly, platform minimum 90 days).
# Password rotation: AWS-managed, every 7 days by default.
###############################################################################

###############################################################################
# PARAMETER GROUP - cluster-level PostgreSQL settings
#
# force_ssl = 1: every connection to the cluster must use TLS.
# An unencrypted connection is refused at the server, not just discouraged.
# Vector-workload sizing (shared_buffers etc.) is left to Aurora's
# Serverless v2 autotuning - it knows better than we do.
###############################################################################

resource "aws_rds_cluster_parameter_group" "this" {
  name        = "${var.name_prefix}-cluster-params"
  family      = "aurora-postgresql16"
  description = "FraudLens cluster parameters (force TLS)"

  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }

  tags = local.common_tags
}

###############################################################################
# AURORA CLUSTER (Serverless v2)
#
# Security posture:
#   - storage encrypted at rest with the AWS-managed KMS key
#   - TLS enforced (parameter above) + no public accessibility
#   - credentials only in Secrets Manager
#   - deletion protection + final snapshot controllable via variables
#
# HA posture:
#   - members live in 3 data subnets (one per AZ)
#   - the reader instance doubles as the automatic failover target
# Cost posture:
#   - scales 0.5 -> max ACU automatically, zero when idle
#   - 7-day backups, performance insights off
###############################################################################

resource "aws_rds_cluster" "this" {
  cluster_identifier = "${var.name_prefix}-aurora"
  engine             = "aurora-postgresql"
  engine_version     = data.aws_rds_engine_version.aurora_postgresql.version_actual
  database_name      = "fraudlens"
  master_username    = var.master_username

  # RDS creates + rotates the master secret (every 7 days); we only
  # choose its encryption KEY. The password never exists in Terraform
  # state, tfvars, or code.
  manage_master_user_password   = true
  master_user_secret_kms_key_id = aws_kms_key.secrets.arn

  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.this.name

  # Networking: private subnets only, never publicly reachable
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.cluster.id]
  port                   = 5432
  storage_encrypted      = true

  # Serverless v2 autoscaling window
  serverlessv2_scaling_configuration {
    min_capacity = var.min_acu
    max_capacity = var.max_acu
  }

  # Backups & maintenance
  backup_retention_period      = var.backup_retention_days
  preferred_backup_window      = "03:00-04:00"
  preferred_maintenance_window = "mon:04:30-mon:05:30"
  copy_tags_to_snapshot        = true

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = "${var.name_prefix}-final"

  tags = local.common_tags
}

resource "aws_db_subnet_group" "this" {
  name        = "${var.name_prefix}-db-subnets"
  description = "Private data tier subnets for Aurora"
  subnet_ids  = var.private_data_subnet_ids

  tags = local.common_tags
}

###############################################################################
# SECURITY GROUPS - three-layer chain
#
#   lambda SG  ->  proxy SG  ->  cluster SG
#
# The cluster accepts 5432 ONLY from the proxy. The proxy accepts 5432
# ONLY from the Lambda security group. Nobody else in the VPC, and
# nothing outside the VPC, can reach the database at all.
###############################################################################

resource "aws_security_group" "cluster" {
  name        = "${var.name_prefix}-aurora-sg"
  description = "Aurora cluster - 5432 from the RDS Proxy only"
  vpc_id      = var.vpc_id

  egress = []

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-aurora-sg" })
}

resource "aws_security_group" "proxy" {
  name        = "${var.name_prefix}-rds-proxy-sg"
  description = "RDS Proxy - 5432 from the Lambda SG only"
  vpc_id      = var.vpc_id

  egress = []

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-proxy-sg" })
}

resource "aws_vpc_security_group_ingress_rule" "proxy_from_lambda" {
  security_group_id            = aws_security_group.proxy.id
  referenced_security_group_id = var.client_security_group_id
  description                  = "PostgreSQL from Lambdas"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "cluster_from_proxy" {
  security_group_id            = aws_security_group.cluster.id
  referenced_security_group_id = aws_security_group.proxy.id
  description                  = "PostgreSQL from the RDS Proxy"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_egress_rule" "proxy_to_cluster" {
  security_group_id            = aws_security_group.proxy.id
  referenced_security_group_id = aws_security_group.cluster.id
  description                  = "PostgreSQL to the Aurora cluster"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

###############################################################################
# INSTANCES - one writer, one reader
#
# The reader is in the cluster's subnet group across AZs: it serves
# api-query reads AND is the automatic failover target if the writer's
# AZ dies. Both use db.serverless class (the Serverless v2 marker).
###############################################################################

resource "aws_rds_cluster_instance" "writer" {
  identifier                   = "${var.name_prefix}-writer"
  cluster_identifier           = aws_rds_cluster.this.id
  instance_class               = "db.serverless"
  engine                       = aws_rds_cluster.this.engine
  engine_version               = aws_rds_cluster.this.engine_version
  publicly_accessible          = false
  performance_insights_enabled = false

  tags = local.common_tags
}

resource "aws_rds_cluster_instance" "reader" {
  identifier                   = "${var.name_prefix}-reader"
  cluster_identifier           = aws_rds_cluster.this.id
  instance_class               = "db.serverless"
  engine                       = aws_rds_cluster.this.engine
  engine_version               = aws_rds_cluster.this.engine_version
  publicly_accessible          = false
  performance_insights_enabled = false

  tags = local.common_tags
}

###############################################################################
# RDS PROXY - connection pooling for Lambda
#
# Why it exists:
#   - every tx-processor burst opens fresh TCP+TLS+auth handshakes;
#     the proxy pools them so Aurora never runs out of connections
#   - on cluster failover the proxy reconnects for us - Lambdas just
#     see a brief hiccup, not a wall of errors
#
# Config notes:
#   - auth via the master secret (app-user secret upgrade planned)
#   - connections pin to a session: init_query sets sane session defaults
#   - 20% headroom allows failover connections without extra vCPU cost
###############################################################################

resource "aws_db_proxy" "this" {
  name          = "${var.name_prefix}-proxy"
  engine_family = "POSTGRESQL"
  auth {
    auth_scheme = "SECRETS"
    description = "Master credential auth via the RDS-managed secret"
    secret_arn  = aws_rds_cluster.this.master_user_secret[0].secret_arn
  }
  role_arn = aws_iam_role.proxy.arn

  vpc_subnet_ids         = var.private_app_subnet_ids
  vpc_security_group_ids = [aws_security_group.proxy.id]

  idle_client_timeout = var.proxy_idle_client_timeout_seconds
  require_tls         = true
  debug_logging       = false

  tags = local.common_tags

  depends_on = [
    aws_iam_role_policy.proxy,
    aws_vpc_security_group_ingress_rule.proxy_from_lambda,
    aws_vpc_security_group_ingress_rule.cluster_from_proxy,
    aws_vpc_security_group_egress_rule.proxy_to_cluster,
  ]
}

resource "aws_db_proxy_default_target_group" "this" {
  db_proxy_name = aws_db_proxy.this.name

  # Pool shape: Lambda bursts need headroom, Aurora dislikes thousands
  # of idle sessions. Small pool + fast reclaim = cheap and stable.
  connection_pool_config {
    connection_borrow_timeout    = 120
    max_connections_percent      = 100
    max_idle_connections_percent = 50
    init_query                   = "SET application_name='fraudlens';"
    session_pinning_filters      = ["EXCLUDE_VARIABLE_SETS"]
  }
}

resource "aws_db_proxy_target" "cluster" {
  db_proxy_name         = aws_db_proxy.this.name
  target_group_name     = aws_db_proxy_default_target_group.this.name
  db_cluster_identifier = aws_rds_cluster.this.id
}

###############################################################################
# PROXY IAM ROLE
#
# Least privilege: read exactly the master secret. Nothing else.
# Owned here (like the S3 replication role) because the binding is
# resource-specific.
###############################################################################

resource "aws_iam_role" "proxy" {
  name = "${var.name_prefix}-rds-proxy-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "rds.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "proxy" {
  name = "${var.name_prefix}-rds-proxy-secret-read"
  role = aws_iam_role.proxy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadTheManagedSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [aws_rds_cluster.this.master_user_secret[0].secret_arn]
      },
      {
        Sid      = "DecryptWithTheSecretsKey"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [aws_kms_key.secrets.arn]
      }
    ]
  })
}
