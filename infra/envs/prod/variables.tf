###############################################################################
# Environment-level inputs for prod.
#
# Use prod.tfvars for operator-selected values. Production safety settings
# are explicit and validated here so an accidental default/override cannot
# make Terraform empty data buckets or destroy stateful services.
###############################################################################

variable "region" {
  description = "AWS region for the whole environment."
  type        = string
  default     = "us-east-1"
}

variable "source_root" {
  description = "Path to the Lambda source/build root, relative to infra/envs/prod unless absolute."
  type        = string
  default     = "../../../lambdas"
}

variable "dr_region" {
  description = "Disaster-recovery region holding the web replica."
  type        = string
  default     = "us-west-2"
}

variable "environment" {
  description = "Environment name - this root module is production-only."
  type        = string
  default     = "prod"

  validation {
    condition     = var.environment == "prod"
    error_message = "infra/envs/prod only supports environment = \"prod\"."
  }
}

variable "name_prefix" {
  description = "Prefix for every resource name; keep within AWS naming limits."
  type        = string
  default     = "fraudlens-prod"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.name_prefix))
    error_message = "name_prefix must be 3-20 lowercase letters, digits, or hyphens."
  }
}

# --- Networking ------------------------------------------------------------

variable "vpc_cidr" {
  description = "VPC IPv4 CIDR block."
  type        = string
  default     = "10.40.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "azs" {
  description = "Availability zones, positionally paired with each subnet CIDR list."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]

  validation {
    condition     = length(var.azs) >= 2 && length(distinct(var.azs)) == length(var.azs)
    error_message = "Configure at least two unique availability zones."
  }
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs (NAT gateway tier); one per AZ."
  type        = list(string)
  default     = ["10.40.1.0/24", "10.40.2.0/24", "10.40.3.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) == length(var.azs) && alltrue([for cidr in var.public_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Provide one valid IPv4 public subnet CIDR for every configured AZ."
  }
}

variable "private_app_subnet_cidrs" {
  description = "Private app subnet CIDRs (Lambdas, RDS Proxy, endpoints); one per AZ."
  type        = list(string)
  default     = ["10.40.11.0/24", "10.40.12.0/24", "10.40.13.0/24"]

  validation {
    condition     = length(var.private_app_subnet_cidrs) == length(var.azs) && alltrue([for cidr in var.private_app_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Provide one valid IPv4 private-app subnet CIDR for every configured AZ."
  }
}

variable "private_data_subnet_cidrs" {
  description = "Private data subnet CIDRs (Aurora); one per AZ."
  type        = list(string)
  default     = ["10.40.21.0/24", "10.40.22.0/24", "10.40.23.0/24"]

  validation {
    condition     = length(var.private_data_subnet_cidrs) == length(var.azs) && alltrue([for cidr in var.private_data_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Provide one valid IPv4 private-data subnet CIDR for every configured AZ."
  }
}

variable "create_nat_gateway" {
  description = "Create one NAT gateway as a non-AWS egress fallback."
  type        = bool
  default     = true
}

variable "enable_flow_logs" {
  description = "Enable REJECT-only VPC flow logs to CloudWatch."
  type        = bool
  default     = false
}

# --- Production safety controls --------------------------------------------

variable "allow_destroy" {
  description = "Explicitly permit destructive production settings for the manually-confirmed destroy workflow."
  type        = bool
  default     = false
}

variable "s3_force_destroy" {
  description = "Allow Terraform to empty buckets during the explicitly confirmed production destroy."
  type        = bool
  default     = false

  validation {
    condition     = var.allow_destroy || var.s3_force_destroy == false
    error_message = "s3_force_destroy can only be enabled when allow_destroy is true."
  }
}

variable "rds_deletion_protection" {
  description = "Protect the Aurora cluster from accidental Terraform deletion."
  type        = bool
  default     = true

  validation {
    condition     = var.allow_destroy || var.rds_deletion_protection
    error_message = "RDS deletion protection can only be disabled when allow_destroy is true."
  }
}

variable "rds_skip_final_snapshot" {
  description = "Must remain false so cluster deletion retains a final snapshot."
  type        = bool
  default     = false

  validation {
    condition     = var.rds_skip_final_snapshot == false
    error_message = "Skipping the final RDS snapshot is not allowed in prod."
  }
}

variable "cognito_deletion_protection" {
  description = "Cognito deletion protection mode."
  type        = string
  default     = "ACTIVE"

  validation {
    condition     = var.allow_destroy || var.cognito_deletion_protection == "ACTIVE"
    error_message = "Cognito deletion protection can only be disabled when allow_destroy is true."
  }
}

# --- Cost / capacity knobs --------------------------------------------------

variable "aurora_min_capacity" {
  description = "Aurora Serverless v2 minimum ACUs."
  type        = number
  default     = 0.5

  validation {
    condition     = var.aurora_min_capacity >= 0.5 && var.aurora_min_capacity <= 128
    error_message = "aurora_min_capacity must be between 0.5 and 128 ACUs."
  }
}

variable "aurora_max_capacity" {
  description = "Aurora Serverless v2 maximum ACUs."
  type        = number
  default     = 4

  validation {
    condition     = var.aurora_max_capacity >= var.aurora_min_capacity && var.aurora_max_capacity <= 128
    error_message = "aurora_max_capacity must be >= aurora_min_capacity and <= 128 ACUs."
  }
}

variable "lambda_reserved_concurrency_processor" {
  description = "Reserved concurrency for tx-processor (cost and downstream load limit)."
  type        = number
  default     = 10

  validation {
    condition     = var.lambda_reserved_concurrency_processor >= 1 && var.lambda_reserved_concurrency_processor <= 1000
    error_message = "Processor reserved concurrency must be between 1 and 1000."
  }
}

variable "alarm_email" {
  description = "Email address subscribed to CloudWatch alarm notifications; empty disables email delivery."
  type        = string
  default     = ""

  validation {
    condition     = var.alarm_email == "" || can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alarm_email))
    error_message = "alarm_email must be empty or a valid email address."
  }
}
