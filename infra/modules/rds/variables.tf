###############################################################################
# RDS module inputs.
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

variable "vpc_id" {
  description = "VPC where the cluster lives (network module)."
  type        = string
}

variable "private_data_subnet_ids" {
  description = "Private data subnets, one per AZ (network module)."
  type        = list(string)
}

variable "private_app_subnet_ids" {
  description = "Private app subnets - RDS Proxy ENIs attach here."
  type        = list(string)
}

variable "client_security_group_id" {
  description = "Security group of the Lambdas that connect through the proxy (network module app-clients SG)."
  type        = string
}

variable "min_acu" {
  description = "Serverless v2 minimum ACUs - 0.5 = cheapest idle."
  type        = number
  default     = 0.5
}

variable "max_acu" {
  description = "Serverless v2 maximum ACUs - burst ceiling for the 5k-batch load."
  type        = number
  default     = 4
}

variable "engine_version" {
  description = "Aurora PostgreSQL major version to select in the current region."
  type        = string
  default     = "16"
}

variable "master_username" {
  description = "Master DB user. Never 'admin' (common brute-force target)."
  type        = string
  default     = "fraudlens_admin"
}

variable "backup_retention_days" {
  description = "Automated backup window (days)."
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Protect the cluster from accidental deletion (real prod: true)."
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "true = destroy without a final snapshot (learning mode)."
  type        = bool
  default     = true
}

variable "proxy_idle_client_timeout_seconds" {
  description = "How long the RDS Proxy holds an idle client connection open."
  type        = number
  default     = 120
}
