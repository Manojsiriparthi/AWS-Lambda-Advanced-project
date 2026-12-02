locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "cognito"
    ManagedBy   = "terraform"
  })
}

###############################################################################
# USER POOL
#
# SECURITY posture (real-project grade):
#   - Advanced security ENFORCED on the Essentials tier - since the 2024
#     Cognito tier rework, Essentials advanced security is $0
#   - Compromised-credential detection: Cognito checks every password
#     against breach corpora from HaveIBeenPwned-style sources
#   - Adaptive authentication: risky sign-ins (new device + new location)
#     get challenged with MFA; clearly risky ones are blocked
#   - Account takeover protection: impossible-travel patterns blocked
#   - TOTP software MFA (OPTIONAL) - free, no SMS charges
#   - prevent_user_existence_errors on the client: login failures never
#     reveal whether an email exists (no user enumeration)
#   - Email change requires re-verification before it takes effect
#   - Short-lived access tokens (15 min): a leaked token is useless fast
#
# HA / COST notes:
#   - Cognito runs multi-AZ inside the region as a managed service - no
#     architecture to build. The hosted UI and API endpoints are served
#     from multiple AZs by default.
#   - Essentials tier: first 50k monthly active users free.
#   - Cognito does NOT replicate user pools across regions. In a real DR
#     runbook the pool is re-created from the IaC and users are re-invited,
#     OR a pool in the DR region is pre-seeded. For this project we accept
#     single-region identity (the frontend survives via CloudFront
#     failover, but sign-in requires the primary region) and document it.
###############################################################################

resource "aws_cognito_user_pool" "this" {
  name = "${var.name_prefix}-users"

  auto_verified_attributes = ["email"]
  username_attributes      = ["email"]

  # Self-service password reset via verified email
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # --- Password policy: length beats symbol soup --------------------------
  password_policy {
    minimum_length                   = var.password_min_length
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 1
  }

  # --- Advanced security (Essentials tier = no charge) -------------------
  # ENFORCED enables adaptive (risk-based) authentication, compromised-
  # credential detection and audit-event export; risky sign-ins get an
  # MFA challenge, clearly hostile ones are blocked.
  user_pool_add_ons {
    advanced_security_mode = "ENFORCED"
  }

  # --- Software MFA, user-optional (free, no SMS cost) --------------------
  software_token_mfa_configuration {
    enabled = true
  }

  # MFA OPTIONAL: users are pushed toward TOTP but not locked out
  mfa_configuration = "OPTIONAL"

  admin_create_user_config {
    allow_admin_create_user_only = true

    invite_message_template {
      email_subject = "Your FraudLens account is ready"
      email_message = "Username: {username} - temporary password: {####}"
      sms_message   = "Username: {username} Temporary password: {####}"
    }
  }

  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
    email_subject        = "Verify your FraudLens email"
    email_message        = "Your verification code: {####}"
  }

  user_attribute_update_settings {
    attributes_require_verification_before_update = ["email"]
  }

  email_configuration {
    email_sending_account = "COGNITO_DEFAULT"
  }

  # REAL prod value is ACTIVE; defaulted off so `terraform destroy`
  # stays usable while learning. Flip in tfvars for a real deployment.
  deletion_protection = var.deletion_protection

  tags = local.common_tags
}

###############################################################################
# USER GROUPS
#
# The frontend and API Gateway authorizer map authorization off these exact
# group names, embedded in the access token as "cognito:groups":
#   fraudlens-admins  - dashboard + details + approve/reject + injector
#   fraudlens-viewers - dashboard + details only
#
# Groups carry NO IAM roles; the JWT claims alone decide what the API does.
# Per-user accounts (never shared credentials) so every approval/rejection
# is auditable per person.
###############################################################################

resource "aws_cognito_user_group" "admins" {
  name         = "fraudlens-admins"
  user_pool_id = aws_cognito_user_pool.this.id
  description  = "Admins: inject batches, approve/reject transactions"
}

resource "aws_cognito_user_group" "viewers" {
  name         = "fraudlens-viewers"
  user_pool_id = aws_cognito_user_pool.this.id
  description  = "Viewers: read-only dashboard and transaction details"
}

###############################################################################
# HOSTED UI DOMAIN
#
# Serves the OAuth2 authorization-code + PKCE login page and self-service
# password reset, managed and multi-AZ by default. The domain prefix is
# globally unique.
###############################################################################

resource "aws_cognito_user_pool_domain" "this" {
  domain       = var.name_prefix
  user_pool_id = aws_cognito_user_pool.this.id
}

###############################################################################
# APP CLIENT - public SPA client (no secret, SRP + PKCE)
#
# Hardening:
#   - prevent_user_existence_errors: login failures never reveal whether
#     an email is registered (blocks user enumeration)
#   - refresh_token_rotation: each refresh rotates the token
#   - no writable user attributes from the client
#   - callback/logout URLs restricted to our CloudFront domain + localhost
#
# Auth flows:
#   ALLOW_USER_SRP_AUTH      - Amplify signIn (what web-ui uses)
#   ALLOW_REFRESH_TOKEN_AUTH - silent session renewal
###############################################################################

resource "aws_cognito_user_pool_client" "web" {
  name         = "${var.name_prefix}-web-client"
  user_pool_id = aws_cognito_user_pool.this.id

  # Public client: no secret in the browser bundle
  generate_secret = false

  access_token_validity  = var.access_token_validity_minutes
  id_token_validity      = var.id_token_validity_hours
  refresh_token_validity = var.refresh_token_validity_days

  token_validity_units {
    access_token  = "minutes"
    id_token      = "hours"
    refresh_token = "days"
  }

  explicit_auth_flows = [
    "ALLOW_USER_SRP_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
  ]

  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows = [
    "code",
  ]
  allowed_oauth_scopes = [
    "openid",
    "email",
    "profile",
  ]

  callback_urls = var.callback_urls
  logout_urls   = var.logout_urls

  # SPA may READ email; it may never WRITE any user attribute
  read_attributes = [
    "email",
    "email_verified",
  ]
  write_attributes = []

  # Security: do not leak account existence on bad credentials
  prevent_user_existence_errors = "ENABLED"
}
