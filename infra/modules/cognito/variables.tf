###############################################################################
# Cognito module inputs.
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

variable "callback_urls" {
  description = "OAuth redirect targets after hosted-UI login (the frontend URLs)."
  type        = list(string)
}

variable "logout_urls" {
  description = "OAuth redirect targets after logout."
  type        = list(string)
}

variable "password_min_length" {
  description = "Minimum password length for pool users."
  type        = number
  default     = 12
}

variable "access_token_validity_minutes" {
  description = "Access token lifetime - short, it is only used for API calls."
  type        = number
  default     = 15
}

variable "id_token_validity_hours" {
  description = "ID token lifetime used by the frontend session."
  type        = number
  default     = 1
}

variable "refresh_token_validity_days" {
  description = "Refresh token lifetime - 'remember me' window."
  type        = number
  default     = 30
}

variable "deletion_protection" {
  description = "ACTIVE protects the pool from accidental deletion (real prod); INACTIVE allows clean teardown while learning."
  type        = string
  default     = "INACTIVE"
}
