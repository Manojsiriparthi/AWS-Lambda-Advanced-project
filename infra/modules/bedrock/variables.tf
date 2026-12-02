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

variable "account_id" {
  description = "AWS account ID."
  type        = string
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
