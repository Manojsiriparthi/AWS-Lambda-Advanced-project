###############################################################################
# FraudLens - Network Module
#
# Provides the private network foundation for the whole platform:
#   - 1 VPC, 3 AZs, 3 subnet tiers (public / private-app / private-data)
#   - 1 NAT gateway (egress fallback for anything that is NOT an AWS service)
#   - VPC endpoints so AWS traffic never leaves the AWS backbone
#     (gateway endpoints are free; interface endpoints are ~$7/mo each)
#
# Cost notes:
#   - Only ONE NAT gateway (~$32/mo) - accepted trade-off: it is a single-AZ
#     egress path, but all critical paths (S3, SQS, RDS, Bedrock, Secrets)
#     stay in-VPC and remain multi-AZ available.
#   - VPC flow logs are OFF by default (enable_flow_logs) to avoid
#     CloudWatch Logs ingestion cost during development.
###############################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
