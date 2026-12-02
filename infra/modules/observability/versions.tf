###############################################################################
# FraudLens - Observability Module
#
# 25 CloudWatch alarms across 5 layers:
#   Lambda (10): errors, duration-p95, throttles per function
#   SQS    (4) : queue depth, oldest message age, DLQ depth, DLQ age
#   RDS    (5) : CPU, connections, replica lag, freeable memory, deadlocks
#   Bedrock(4) : invocation errors, latency-p95, throttles, guardrail blocks
#   S3     (1) : data bucket 4xx errors (broken event pipeline signal)
#
# 1 CloudWatch Dashboard: single pane showing all layers + GenAI metrics
# 1 SNS topic: all alarms converge here (one email subscription)
###############################################################################

terraform {
  required_version = ">= 1.11.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
