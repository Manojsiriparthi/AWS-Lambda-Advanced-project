###############################################################################
# FraudLens - Lambda Module
#
# Five functions, one per pipeline job:
#   tx-processor  SQS      -> AI scoring (Bedrock), pgvector write, RDS upsert
#   api-query     HTTP API -> list / detail / stats reads (reader endpoint)
#   api-action    HTTP API -> approve/reject + inject (admin group enforced)
#   trainer       cron     -> refresh embeddings + few-shot set (daily)
#   dlq-handler   DLQ      -> inspect failures, log reason to audit bucket
#
# Each execution role is scoped to the resources and actions its function
# needs; Bedrock invoke permissions use "*" for inference-profile compatibility.
#
# All functions live in the private-app subnets and use the VPC endpoints
# (S3, SQS, Bedrock, Secrets) from the network module.
###############################################################################

terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}
