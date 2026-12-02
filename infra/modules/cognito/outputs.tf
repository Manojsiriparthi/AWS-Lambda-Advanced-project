###############################################################################
# Cognito module outputs - consumed by apigw (authorizer), the frontend
# .env build, and printed after apply for humans.
###############################################################################

output "user_pool_id" {
  description = "Cognito user pool ID - VITE_COGNITO_USER_POOL_ID in web-ui."
  value       = aws_cognito_user_pool.this.id
}

output "user_pool_arn" {
  description = "Pool ARN - goes into the API Gateway Cognito authorizer."
  value       = aws_cognito_user_pool.this.arn
}

output "client_id" {
  description = "SPA app client ID - VITE_COGNITO_CLIENT_ID in web-ui."
  value       = aws_cognito_user_pool_client.web.id
}

output "hosted_ui_domain" {
  description = "Hosted UI base URL, e.g. https://fraudlens-prod.auth.us-east-1.amazoncognito.com"
  value       = "https://${aws_cognito_user_pool_domain.this.domain}.auth.${split("-", aws_cognito_user_pool.this.id)[1]}.amazoncognito.com"
}

output "admins_group_name" {
  description = "Group name checked by API authorizer + frontend for admin routes."
  value       = aws_cognito_user_group.admins.name
}

output "viewers_group_name" {
  description = "Read-only viewer group name."
  value       = aws_cognito_user_group.viewers.name
}
