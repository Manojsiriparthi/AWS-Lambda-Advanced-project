###############################################################################
# FraudLens - S3 Module
#
# Four buckets + the DR story for the web tier:
#   1. data bucket    - raw transactions + training data (frequently accessed)
#   2. audit bucket   - AI outputs / audit logs (lifecycle: 3-month transition)
#   3. web bucket      - React frontend (frequently accessed)
#   4. web DR bucket   - replica in a second region (region failure failover)
#
# Uses TWO providers:
#   aws     - primary region (us-east-1)
#   aws.dr  - disaster recovery region (us-west-2), aliased provider
#             passed in from envs/prod/provider.tf
#
# CloudFront sits in front of the web buckets with an origin FAILOVER
# group: primary -> DR. If the primary region's bucket is unavailable,
# CloudFront serves the replica with zero DNS changes.
###############################################################################

terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source                = "hashicorp/aws"
      version               = "~> 5.0"
      configuration_aliases = [aws.dr]
    }
  }
}
