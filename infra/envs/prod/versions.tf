###############################################################################
# Root module: version pinning + remote state backend.
#
# Backend: S3 with NATIVE locking (Terraform >= 1.11) - no DynamoDB lock
# table needed. The bucket is created ONCE outside Terraform by running:
#   bash scripts/bootstrap-state.sh
# (it must exist before `terraform init`)
#
# NOTE: replace <ACCOUNT_ID> with your AWS account ID before running init.
#
# Settings:
#   use_lockfile - S3-native conditional-write locking (DynamoDB deprecated)
#   encrypt      - server-side encryption at rest
#   key          - one state object per environment (prod/terraform.tfstate)
###############################################################################
terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "fraudlens-tfstate-<ACCOUNT_ID>"
    key          = "prod/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
    encrypt      = true
  }
}
