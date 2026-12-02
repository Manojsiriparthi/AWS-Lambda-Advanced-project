###############################################################################
# SQS module inputs.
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

variable "account_id" {
  description = "AWS account ID - used in the KMS key policy root principal."
  type        = string
}

variable "tags" {
  description = "Extra tags merged into every resource."
  type        = map(string)
  default     = {}
}

variable "visibility_timeout_seconds" {
  description = "Must exceed tx-processor Lambda timeout (120s). Default 300s."
  type        = number
  default     = 300
}

variable "max_receive_count" {
  description = "Delivery attempts before moving to the DLQ."
  type        = number
  default     = 3
}

variable "message_retention_seconds" {
  description = "How long messages survive if unprocessed."
  type        = number
  default     = 345600
}

variable "data_bucket_id" {
  description = "Data bucket name for S3 event notification when S3 integration is enabled."
  type        = string
  default     = ""
}

variable "data_bucket_arn" {
  description = "Data bucket ARN for the queue policy SourceArn condition when S3 integration is enabled."
  type        = string
  default     = ""
}

variable "enable_s3_integration" {
  description = "Create the S3-to-SQS queue policy and event notification."
  type        = bool
  default     = false
}
