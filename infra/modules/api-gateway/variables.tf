###############################################################################
# API Gateway module inputs.
###############################################################################

variable "name_prefix" {
  description = "Naming prefix, e.g. 'fraudlens-prod'."
  type        = string
}

variable "environment" {
  description = "Environment tag value (prod)."
  type        = string
  default     = "prod"
}

variable "tags" {
  description = "Extra tags merged into every resource this module creates."
  type        = map(string)
  default     = {}
}

# --- Cognito (JWT authorizer) ----------------------------------------------

variable "cognito_user_pool_arn" {
  description = "User pool ARN - the only issuer of accepted JWTs."
  type        = string
}

variable "cognito_client_id" {
  description = "App client ID - the only accepted audience claim."
  type        = string
}

variable "cognito_issuer_url" {
  description = "Pool issuer URL, e.g. https://cognito-idp.<region>.amazonaws.com/<pool_id>."
  type        = string
}

# --- Backend Lambda ---------------------------------------------------------

variable "api_query_lambda_invoke_arn" {
  description = "QUALIFIED live-alias ARN of the api-query Lambda - the integration_uri."
  type        = string
}

variable "api_action_lambda_invoke_arn" {
  description = "QUALIFIED live-alias ARN of the api-action Lambda - admin routes."
  type        = string
}

# --- Throttling / limits ------------------------------------------------------

variable "throttle_rate_per_second" {
  description = "Steady-state requests per second allowed at the stage."
  type        = number
  default     = 25
}

variable "throttle_burst_limit" {
  description = "Burst ceiling (short spikes) allowed at the stage."
  type        = number
  default     = 50
}

variable "log_retention_days" {
  description = "Access-log retention - short because CloudTrail + Lambda logs hold the audit trail."
  type        = number
  default     = 7
}

# --- CORS -------------------------------------------------------------------

variable "allowed_origins" {
  description = "Browser origins permitted to call the API (frontend domain + localhost dev)."
  type        = list(string)
  default     = ["*"]
}
