###############################################################################
# AWS providers - configured ONCE here, never inside modules.
#
# Two aliases:
#   aws     - primary region (us-east-1), used by every module
#   aws.dr  - disaster-recovery region, used ONLY by the web replica bucket
#             and its S3 replication target in modules/s3
#
# Every module inherits default tags via both aliases.
###############################################################################

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "FraudLens"
      Environment = var.environment
      ManagedBy   = "terraform"
      Repo        = "AWS-Lambda-Advanced-project"
    }
  }
}

provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = {
      Project     = "FraudLens"
      Environment = var.environment
      ManagedBy   = "terraform"
      Repo        = "AWS-Lambda-Advanced-project"
    }
  }
}
