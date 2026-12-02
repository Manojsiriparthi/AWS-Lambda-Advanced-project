###############################################################################
# S3 module inputs.
###############################################################################

variable "name_prefix" {
  description = "Naming prefix for every bucket, e.g. 'fraudlens-prod'."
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

variable "dr_region" {
  description = "Second region holding the web replica (disaster recovery)."
  type        = string
  default     = "us-west-2"
}

# --- Lifecycle tuning -------------------------------------------------------

variable "raw_ia_after_days" {
  description = "Days before raw transactions move to Standard-IA (cheaper, still fast)."
  type        = number
  default     = 30
}

variable "raw_glacier_after_days" {
  description = "Days before raw transactions move to Glacier Instant Retrieval."
  type        = number
  default     = 90
}

variable "raw_expire_after_days" {
  description = "Days before raw transaction objects are deleted entirely."
  type        = number
  default     = 365
}

variable "audit_glacier_after_days" {
  description = "Days before audit logs move to Glacier (3 months = 90)."
  type        = number
  default     = 90
}

variable "audit_expire_after_days" {
  description = "Days before audit log VERSIONS are deleted (7 years style retention, noncurrent)."
  type        = number
  default     = 2555
}

variable "web_noncurrent_expire_days" {
  description = "Days before old frontend versions are cleaned up (fast rollback window, cheap)."
  type        = number
  default     = 30
}

variable "force_destroy" {
  description = "Allow terraform destroy to empty the buckets - true for a learning project, false for real prod."
  type        = bool
  default     = true
}
