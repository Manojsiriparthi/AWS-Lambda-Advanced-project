###############################################################################
# FraudLens - Lambda Module
#
# Six functions, one per pipeline job:
#   dispatcher    S3 event  -> read raw batch, fan out messages to SQS
#   tx-processor  SQS      -> AI scoring (Bedrock), pgvector write, RDS upsert
#   api-query     HTTP API -> list / detail / stats reads (reader endpoint)
#   api-action    HTTP API -> approve/reject + inject (admin group enforced)
#   trainer       cron     -> refresh embeddings + few-shot set (daily)
#   dlq-handler   DLQ      -> inspect failures, log reason to audit bucket
#
# Roles are deliberately BROAD placeholders right now (the agreed plan):
# the final iam module narrows each role to exactly the resources it
# touched once everything exists. The placeholder is commented as such
# so nobody mistakes it for production-grade.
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
