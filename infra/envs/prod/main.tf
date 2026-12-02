###############################################################################
# FraudLens - prod environment
# Run from this directory after configuring the remote state backend:
#   bash ../../../scripts/make-lambda-zips.sh
#   terraform init -backend-config=backend.hcl
#   terraform plan -var-file=prod.tfvars
#   terraform apply -var-file=prod.tfvars
###############################################################################

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# ---------------------------------------------------------------------------
# 1. NETWORK
# ---------------------------------------------------------------------------
module "network" {
  source = "../../modules/network"

  name_prefix               = var.name_prefix
  region                    = var.region
  environment               = var.environment
  vpc_cidr                  = var.vpc_cidr
  azs                       = var.azs
  public_subnet_cidrs       = var.public_subnet_cidrs
  private_app_subnet_cidrs  = var.private_app_subnet_cidrs
  private_data_subnet_cidrs = var.private_data_subnet_cidrs
  create_nat_gateway        = var.create_nat_gateway
  enable_flow_logs          = var.enable_flow_logs
}

# ---------------------------------------------------------------------------
# 2. S3 (needs DR provider alias - defined in provider.tf)
# ---------------------------------------------------------------------------
module "s3" {
  source = "../../modules/s3"

  providers = {
    aws    = aws
    aws.dr = aws.dr
  }

  name_prefix   = var.name_prefix
  environment   = var.environment
  dr_region     = var.dr_region
  force_destroy = var.s3_force_destroy
}

# ---------------------------------------------------------------------------
# 3. SQS (needs data bucket to wire S3 event notification)
# ---------------------------------------------------------------------------
module "sqs" {
  source = "../../modules/sqs"

  name_prefix           = var.name_prefix
  environment           = var.environment
  account_id            = data.aws_caller_identity.current.account_id
  data_bucket_id        = module.s3.data_bucket_id
  data_bucket_arn       = module.s3.data_bucket_arn
  enable_s3_integration = true
}

# ---------------------------------------------------------------------------
# 4. RDS
# ---------------------------------------------------------------------------
module "rds" {
  source = "../../modules/rds"

  name_prefix              = var.name_prefix
  environment              = var.environment
  vpc_id                   = module.network.vpc_id
  private_data_subnet_ids  = module.network.private_data_subnet_ids
  private_app_subnet_ids   = module.network.private_app_subnet_ids
  client_security_group_id = module.network.app_clients_security_group_id
  min_acu                  = var.aurora_min_capacity
  max_acu                  = var.aurora_max_capacity
  deletion_protection      = var.rds_deletion_protection
  skip_final_snapshot      = var.rds_skip_final_snapshot
}

# ---------------------------------------------------------------------------
# 5. COGNITO
# ---------------------------------------------------------------------------
module "cognito" {
  source = "../../modules/cognito"

  name_prefix         = var.name_prefix
  environment         = var.environment
  deletion_protection = var.cognito_deletion_protection

  callback_urls = [
    "https://${module.s3.cloudfront_domain}/",
    "http://localhost:5173/",
  ]
  logout_urls = [
    "https://${module.s3.cloudfront_domain}/",
    "http://localhost:5173/",
  ]
}

# ---------------------------------------------------------------------------
# 6. API GATEWAY
# ---------------------------------------------------------------------------
module "api_gateway" {
  source = "../../modules/api-gateway"

  name_prefix = var.name_prefix
  environment = var.environment

  cognito_user_pool_arn = module.cognito.user_pool_arn
  cognito_client_id     = module.cognito.client_id
  cognito_issuer_url    = "https://cognito-idp.${var.region}.amazonaws.com/${module.cognito.user_pool_id}"

  api_query_lambda_invoke_arn  = module.lambda.alias_arn
  api_action_lambda_invoke_arn = module.lambda.action_alias_arn

  allowed_origins = [
    "https://${module.s3.cloudfront_domain}",
    "http://localhost:5173",
  ]
}

# ---------------------------------------------------------------------------
# 7. BEDROCK (guardrail + invocation logging)
# ---------------------------------------------------------------------------
module "bedrock" {
  source = "../../modules/bedrock"

  name_prefix      = var.name_prefix
  environment      = var.environment
  account_id       = data.aws_caller_identity.current.account_id
  audit_bucket_arn = module.s3.audit_bucket_arn
}

# ---------------------------------------------------------------------------
# 8. LAMBDA (all application functions)
# ---------------------------------------------------------------------------
module "lambda" {
  source = "../../modules/lambda"

  # Lambdas depend on the complete private network, including service endpoints.
  depends_on = [module.network]

  source_root              = var.source_root
  name_prefix              = var.name_prefix
  environment              = var.environment
  private_app_subnet_ids   = module.network.private_app_subnet_ids
  lambda_security_group_id = module.network.app_clients_security_group_id

  rds_proxy_endpoint    = module.rds.proxy_endpoint
  rds_master_secret_arn = module.rds.master_secret_arn
  db_secret_kms_key_arn = module.rds.secrets_kms_key_arn
  db_name               = module.rds.database_name

  data_bucket_arn   = module.s3.data_bucket_arn
  data_bucket_name  = module.s3.data_bucket_id
  audit_bucket_arn  = module.s3.audit_bucket_arn
  audit_bucket_name = module.s3.audit_bucket_id

  sqs_queue_arn   = module.sqs.queue_arn
  sqs_kms_key_arn = module.sqs.kms_key_arn
  dlq_arn         = module.sqs.dlq_arn

  guardrail_id      = module.bedrock.guardrail_id
  guardrail_version = module.bedrock.guardrail_version

  reserved_concurrency           = 5
  processor_reserved_concurrency = var.lambda_reserved_concurrency_processor
  alarm_email                    = var.alarm_email

  allowed_origin = "https://${module.s3.cloudfront_domain}"
}

# ---------------------------------------------------------------------------
# 9. OBSERVABILITY
# ---------------------------------------------------------------------------
module "observability" {
  source = "../../modules/observability"

  name_prefix = var.name_prefix
  environment = var.environment
  region      = var.region
  alarm_email = var.alarm_email

  api_query_function_name    = module.lambda.function_name
  api_action_function_name   = module.lambda.action_function_name
  tx_processor_function_name = module.lambda.processor_function_name
  dlq_handler_function_name  = module.lambda.dlq_handler_function_name
  trainer_function_name      = module.lambda.trainer_function_name

  api_query_alias_arn    = module.lambda.alias_arn
  api_action_alias_arn   = module.lambda.action_alias_arn
  tx_processor_alias_arn = module.lambda.processor_alias_arn

  sqs_queue_name = module.sqs.queue_name
  dlq_name       = module.sqs.dlq_name

  rds_cluster_id = module.rds.cluster_id

  bedrock_log_group = module.bedrock.invocation_log_group

  data_bucket_name  = module.s3.data_bucket_id
  audit_bucket_name = module.s3.audit_bucket_id
}
