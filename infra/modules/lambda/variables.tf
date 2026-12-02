###############################################################################
# Lambda module inputs - single sync function: api-query
###############################################################################

variable "name_prefix" {
  description = "Naming prefix, e.g. 'fraudlens-prod'."
  type        = string
}

variable "environment" {
  description = "Environment tag value (prod)."
  type        = string
  default     = "prod"
}

variable "tags" {
  description = "Extra tags merged into every resource this module creates."
  type        = map(string)
  default     = {}
}

variable "private_app_subnet_ids" {
  description = "App-tier subnets for the Lambda ENI."
  type        = list(string)
}

variable "lambda_security_group_id" {
  description = "The app-clients SG (network module) - only allowed proxy client."
  type        = string
}

variable "rds_proxy_endpoint" {
  description = "RDS Proxy endpoint - the only DB entry point for this Lambda."
  type        = string
}

variable "rds_master_secret_arn" {
  description = "Secrets Manager ARN for DB credentials (rds module, RDS-managed secret)."
  type        = string
}

variable "db_secret_kms_key_arn" {
  description = "Dedicated CMK that encrypts the DB secret - the Lambda must decrypt with exactly this key."
  type        = string
}

variable "db_name" {
  description = "Logical database name."
  type        = string
  default     = "fraudlens"
}

variable "alias_name" {
  description = "Published alias the API Gateway integration points at."
  type        = string
  default     = "live"
}

variable "reserved_concurrency" {
  description = "Reserved concurrency - isolates this function from account-level bursts."
  type        = number
  default     = 5
}

variable "memory_mb" {
  description = "Function memory."
  type        = number
  default     = 512
}

variable "timeout_seconds" {
  description = "Sync API timeout - must stay under the API integration timeout (10s)."
  type        = number
  default     = 9
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention."
  type        = number
  default     = 7
}

variable "allowed_origin" {
  description = "CORS origin returned on preflight/actual responses."
  type        = string
  default     = "*"
}

variable "alarm_email" {
  description = "Email subscribed to the function alarm SNS topic (empty = alarms exist, nobody notified)."
  type        = string
  default     = ""
}variable "source_root" {
  description = "Path to the lambdas/ source root, relative to this module."
  type        = string
  default     = "../../../lambdas"
}

variable "api_execution_arn" {
  description = "api-gateway module execution ARN - scopes the invoke permission to OUR API only."
  type        = string
}

variable "data_bucket_arn" {
  description = "Data bucket ARN - api-action needs s3:PutObject on raw-transactions/*."
  type        = string
}

variable "data_bucket_name" {
  description = "Data bucket name - passed as DATA_BUCKET env var to api-action."
  type        = string
}

variable "audit_bucket_arn" {
  description = "Audit bucket ARN - tx-processor writes AI outputs here."
  type        = string
}

variable "audit_bucket_name" {
  description = "Audit bucket name - passed as AUDIT_BUCKET env var to tx-processor."
  type        = string
}

variable "sqs_queue_arn" {
  description = "Processing queue ARN - event source for tx-processor."
  type        = string
}

variable "bedrock_model_id" {
  description = "Nova Pro model ID."
  type        = string
  default     = "us.amazon.nova-pro-v1:0"
}

variable "bedrock_embedding_model_id" {
  description = "Titan embed model ID."
  type        = string
  default     = "amazon.titan-embed-text-v2:0"
}

variable "processor_reserved_concurrency" {
  description = "Reserved concurrency for tx-processor - caps cost during 5k-batch load."
  type        = number
  default     = 10
}

variable "processor_memory_mb" {
  description = "Memory for tx-processor (Bedrock payload + pgvector)."
  type        = number
  default     = 1024
}

variable "sqs_kms_key_arn" {
  description = "SQS CMK ARN - tx-processor needs kms:Decrypt to read encrypted messages."
  type        = string
}

variable "dlq_arn" {
  description = "Dead-letter queue ARN - event source for the dlq-handler Lambda."
  type        = string
}

variable "guardrail_id" {
  description = "Bedrock guardrail ID - passed to Nova Pro invoke calls."
  type        = string
  default     = ""
}

variable "guardrail_version" {
  description = "Bedrock guardrail version."
  type        = string
  default     = "DRAFT"
}
