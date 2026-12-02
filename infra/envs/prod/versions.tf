###############################################################################
# Root module: version pinning + remote state backend.
#
# deploy.sh creates backend.hcl and prepares its bucket when needed. For manual
# setup, copy backend.hcl.example to backend.hcl, set a globally unique bucket
# name, create the bucket with versioning/encryption/public-access blocking, then:
#   terraform init -reconfigure -backend-config=backend.hcl
#
# State is stored under prod/terraform.tfstate and uses S3 native locking.
# backend.hcl is intentionally operator-specific and must not be committed.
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
    key          = "prod/terraform.tfstate"
    region       = "us-east-1" # Override via backend.hcl if the state bucket is elsewhere.
    use_lockfile = true
    encrypt      = true
  }
}
