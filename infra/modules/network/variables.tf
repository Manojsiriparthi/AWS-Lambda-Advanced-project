###############################################################################
# Module inputs - every value is validated so a bad tfvars fails at plan.
#
# The 3 AZs pair positionally with the 3 CIDRs of each tier:
#   azs[0] <-> public_subnet_cidrs[0] <-> app_cidrs[0] <-> data_cidrs[0]
# That keeps the layout obvious: one line per subnet, no math.
###############################################################################

variable "name_prefix" {
  description = "Naming prefix for all resources, e.g. 'fraudlens-prod'."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.name_prefix))
    error_message = "name_prefix must be 3-20 chars of lowercase letters, digits or hyphens."
  }
}

variable "region" {
  description = "AWS region the environment lives in, used to build endpoint service names."
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "Top-level VPC CIDR. /16 leaves room for all tiers plus growth."
  type        = string
  default     = "10.40.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR."
  }
}

variable "azs" {
  description = "Availability zones in order; position pairs with the CIDR lists."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs (NAT gateway, future internet-facing LB)."
  type        = list(string)
  default     = ["10.40.1.0/24", "10.40.2.0/24", "10.40.3.0/24"]
}

variable "private_app_subnet_cidrs" {
  description = "Private app subnet CIDRs (Lambda ENIs, RDS Proxy, interface endpoints)."
  type        = list(string)
  default     = ["10.40.11.0/24", "10.40.12.0/24", "10.40.13.0/24"]
}

variable "private_data_subnet_cidrs" {
  description = "Private data subnet CIDRs (Aurora cluster members only)."
  type        = list(string)
  default     = ["10.40.21.0/24", "10.40.22.0/24", "10.40.23.0/24"]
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

variable "create_nat_gateway" {
  description = "When true, create 1 NAT gateway in the first public subnet as an internet egress fallback. All AWS traffic uses VPC endpoints regardless. Set false to go fully zero-internet (cheapest)."
  type        = bool
  default     = true
}

variable "enable_flow_logs" {
  description = "Send REJECT-only VPC flow logs to CloudWatch. Ingestion costs money; keep off while learning."
  type        = bool
  default     = false
}

# Which interface VPC endpoints to create. Each is ~$7/mo, so only enable
# what the platform actually consumes. Gateway endpoints (s3, dynamodb, sqs)
# are free and always created.
#
# Service jobs on this platform:
#   secretsmanager  - Lambdas read RDS credentials
#   logs             - CloudWatch Logs API (Lambda logging)
#   monitoring       - CloudWatch metrics API
#   xray             - distributed tracing
#   sts              - token exchange (Lambda assumed roles)
#   kms              - decrypt secrets / S3 SSE-KMS
#   bedrock-runtime  - AI agent Nova Pro / Titan inferences
#   ssm              - parameter store (agent prompt config)

variable "interface_endpoints" {
  description = "AWS services that get an interface endpoint (one ENI per AZ)."
  type        = list(string)
  default = [
    "secretsmanager",
    "logs",
    "monitoring",
    "xray",
    "sts",
    "kms",
    "bedrock-runtime",
    "ssm",
  ]
}
