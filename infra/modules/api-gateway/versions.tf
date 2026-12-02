###############################################################################
# FraudLens - API Gateway Module (HTTP API v2)
#
# Current phase - the frontend READ path:
#   GET  /transactions                list (pagination + status filter)
#   GET  /transactions/{id}           full detail incl. AI decision panel
#   GET  /stats                       dashboard aggregates (visuals)
#   GET  /health                      unauthenticated liveness probe
#   OPTIONS (routes)                  unauthenticated CORS preflight
#
# Next phase (returns with the api-action Lambda):
#   POST /transactions/{id}/decision  admin: approve / reject PENDING
#   POST /inject                      admin: batch upload to S3 raw
#
# Why HTTP API (v2) instead of REST API:
#   - ~1/5 the per-request price, no per-route charges
#   - native Cognito JWT authorizer
#   - auto-deploy stages
#   - managed multi-AZ by default
#
# HA:
#   - HTTP APIs are served from multiple AZs in the region automatically
#   - the two backing Lambdas are regional (multi-AZ) by nature
#   - RDS read path goes through RDS Proxy + read replica (rds module)
#
# SECURITY:
#   - every data route requires a valid Cognito JWT (issuer + audience
#     pinned to OUR pool/client)
#   - admin routes: the JWT gets you in the door, the Lambda checks
#     cognito:groups for fraudlens-admins before mutating anything
#   - throttling at the stage level caps abuse
#   - CORS preflight unauthenticated (browsers cannot send the token)
#
# COST:
#   - no usage plans / API keys (internal app, JWT is the gate)
#   - access logs kept 7 days only
#   - no WAF (no public internet attack surface worth the $10/mo;
#     add one if this ever faces the public internet for real)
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
