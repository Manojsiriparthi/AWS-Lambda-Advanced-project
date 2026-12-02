###############################################################################
# Environment-level inputs for prod.
#
# These are the ONLY knobs an operator touches; everything else comes from
# module defaults or constants inside the modules themselves.
###############################################################################

variable "region" {
  description = "AWS region for the whole environment."
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "Disaster-recovery region holding the web replica (S3 replication + CloudFront failover)."
  type        = string
  default     = "us-west-2"
}

variable "environment" {
  description = "Environment name - used in resource names and tags."
  type        = string
  default     = "prod"
}

variable "name_prefix" {
  description = "Prefix for every resource name, e.g. fraudlens-prod."
  type        = string
  default     = "fraudlens-prod"
}

# --- Networking ------------------------------------------------------------

variable "vpc_cidr" {
  description = "VPC CIDR block."
  type        = string
  default     = "10.40.0.0/16"
}

variable "azs" {
  description = "Availability zones in order; must match the subnet CIDR lists."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs (NAT gateway tier)."
  type        = list(string)
  default     = ["10.40.1.0/24", "10.40.2.0/24", "10.40.3.0/24"]
}

variable "private_app_subnet_cidrs" {
  description = "Private app subnet CIDRs (Lambdas, RDS Proxy, endpoints)."
  type        = list(string)
  default     = ["10.40.11.0/24", "10.40.12.0/24", "10.40.13.0/24"]
}

variable "private_data_subnet_cidrs" {
  description = "Private data subnet CIDRs (Aurora)."
  type        = list(string)
  default     = ["10.40.21.0/24", "10.40.22.0/24", "10.40.23.0/24"]
}

variable "create_nat_gateway" {
  description = "Keep 1 NAT gateway as egress fallback; all AWS traffic uses VPC endpoints anyway."
  type        = bool
  default     = true
}

variable "enable_flow_logs" {
  description = "REJECT-only VPC flow logs to CloudWatch (off = cheapest)."
  type        = bool
  default     = false
}

# --- Cost / size knobs (used by later modules) ------------------------------

variable "aurora_min_capacity" {
  description = "Aurora Serverless v2 minimum ACUs - 0.5 = near-free idle."
  type        = number
  default     = 0.5
}

variable "aurora_max_capacity" {
  description = "Aurora Serverless v2 maximum ACUs."
  type        = number
  default     = 4
}

variable "lambda_reserved_concurrency_processor" {
  description = "Reserved concurrency for tx-processor (caps blast radius + cost)."
  type        = number
  default     = 10
}

variable "alarm_email" {
  description = "Email address subscribed to all CloudWatch alarm notifications."
  type        = string
  default     = ""
}
