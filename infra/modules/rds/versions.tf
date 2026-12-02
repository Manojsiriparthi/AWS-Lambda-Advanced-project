###############################################################################
# FraudLens - RDS Module (Aurora PostgreSQL Serverless v2)
#
# The transaction store + vector store in one engine:
#   - transactions, decision_history, training_samples tables
#   - pgvector embeddings (similarity search for the AI panel)
#
# Architecture:
#   writer instance  - pipeline + admin writes (failover target: reader)
#   reader instance  - api-query reads + dashboards
#   RDS Proxy        - connection pooling for Lambdas
#   Credentials      - FULLY MANAGED by RDS (manage_master_user_password):
#                      generated, stored in Secrets Manager (encrypted
#                      with our dedicated CMK), auto-rotated. No rotation
#                      Lambda, no password in Terraform state.
#
# HA: 3 data subnets, in-cluster failover, multi-AZ proxy.
# COST: Serverless v2 0.5-4 ACU, 7-day backups, insights off.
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
