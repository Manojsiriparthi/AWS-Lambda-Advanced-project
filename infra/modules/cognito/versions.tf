###############################################################################
# FraudLens - Cognito Module
#
# Handles authentication for the FraudLens web UI:
#   - 1 user pool with a strong password policy
#   - 2 user groups: fraudlens-admins / fraudlens-viewers
#     (these exact names are checked by the frontend's role logic and by
#      the API Gateway authorizer for admin-only routes)
#   - 1 public app client for the React SPA (Amplify v6)
#   - Hosted UI domain for OAuth2 authorization-code + PKCE flows
#
# Cost: the standard tier - $0 for the first 50k MAUs. Advanced security
# features (compromised-credential detection, adaptive auth) are paid and
# stay OFF for this learning project.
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
