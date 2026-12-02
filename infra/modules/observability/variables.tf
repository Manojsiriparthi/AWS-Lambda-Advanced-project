###############################################################################
# Observability module inputs.
###############################################################################

variable "name_prefix" {
  type = string
}
variable "environment" {
  type    = string
  default = "prod"
}
variable "region" {
  type    = string
  default = "us-east-1"
}
variable "tags" {
  type    = map(string)
  default = {}
}
variable "alarm_email" {
  description = "Email for all alarm notifications."
  type        = string
  default     = ""
}

# --- Lambda function names ---------------------------------------------------
variable "api_query_function_name" { type = string }
variable "api_action_function_name" { type = string }
variable "tx_processor_function_name" { type = string }
variable "dlq_handler_function_name" { type = string }
variable "trainer_function_name" { type = string }

# --- Lambda alias ARNs (alarms use alias dimension) -------------------------
variable "api_query_alias_arn" { type = string }
variable "api_action_alias_arn" { type = string }
variable "tx_processor_alias_arn" { type = string }

# --- SQS queue names --------------------------------------------------------
variable "sqs_queue_name" { type = string }
variable "dlq_name" { type = string }

# --- RDS cluster identifiers ------------------------------------------------
variable "rds_cluster_id" { type = string }

# --- Bedrock log group (GenAI observability) --------------------------------
variable "bedrock_log_group" { type = string }

# --- S3 bucket names for size metrics --------------------------------------
variable "data_bucket_name" { type = string }
variable "audit_bucket_name" { type = string }
