###############################################################################
# Root module: version pinning + remote state backend.
#
# The state bucket must be created once before Terraform init. Copy
# backend.hcl.example to backend.hcl, set a globally unique bucket name,
# create that bucket with versioning/encryption/public-access blocking, then:
#   terraform init -backend-config=backend.hcl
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
