###############################################################################
# Bedrock module inputs.
###############################################################################

variable "name_prefix" {
  description = "Naming prefix, e.g. 'fraudlens-prod'."
  type        = string
}

variable "environment" {
  description = "Environment tag value."
  type        = string
  default     = "prod"
}

variable "tags" {
  description = "Extra tags merged into every resource."
  type        = map(string)
  default     = {}
}

variable "region" {
  description = "AWS region (used to construct model ARNs)."
  type        = string
  default     = "us-east-1"
}

variable "account_id" {
  description = "AWS account ID."
  type        = string
}

# Which models each role may call (principle of least privilege).
variable "scoring_model_id" {
  description = "Nova Pro model ID for transaction scoring."
  type        = string
  default     = "us.amazon.nova-pro-v1:0"
}

variable "embedding_model_id" {
  description = "Titan embed model ID."
  type        = string
  default     = "amazon.titan-embed-text-v2:0"
}

variable "audit_bucket_arn" {
  description = "Audit bucket ARN - invocation logs land here."
  type        = string
}

variable "log_retention_days" {
  description = "CloudWatch log group retention for Bedrock invocation logs."
  type        = number
  default     = 7
}
