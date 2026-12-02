###############################################################################
# FraudLens - Bedrock Module
#
# What Terraform manages for Bedrock:
#   1. Model invocation logging -> CloudWatch + S3 (GenAI observability)
#   2. Guardrail - blocks PII leakage and harmful content in AI responses
#   3. IAM resource-based policy on the account's model access
#      (Bedrock doesn't support per-model ARN scoping in identity policies,
#       but we can restrict WHICH models a role may invoke via a condition)
#
# What Terraform does NOT manage here:
#   - Model access enablement (done once in the AWS console per region)
#   - AgentCore runtime (no Terraform resource yet - provisioned via SDK)
#
# The two models used by this platform:
#   amazon.titan-embed-text-v2:0  - 1024-d embeddings (trainer + tx-processor)
#   us.amazon.nova-pro-v1:0       - fraud scoring (tx-processor)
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
