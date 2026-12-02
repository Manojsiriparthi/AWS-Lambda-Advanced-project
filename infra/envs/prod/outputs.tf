###############################################################################
# Root outputs - printed after `terraform apply`, copied into .env.production
###############################################################################

output "cloudfront_url" {
  description = "Frontend URL - open this after deploy."
  value       = "https://${module.s3.cloudfront_domain}"
}

output "cognito_user_pool_id" {
  description = "VITE_COGNITO_USER_POOL_ID"
  value       = module.cognito.user_pool_id
}

output "cognito_client_id" {
  description = "VITE_COGNITO_CLIENT_ID"
  value       = module.cognito.client_id
}

output "cognito_hosted_ui_url" {
  description = "Cognito Hosted UI base URL."
  value       = module.cognito.hosted_ui_domain
}

output "api_endpoint" {
  description = "VITE_API_BASE_URL"
  value       = module.api_gateway.api_endpoint
}

output "web_bucket_name" {
  description = "aws s3 sync dist/ s3://<this> after npm run build"
  value       = module.s3.web_bucket_id
}

output "cloudfront_distribution_id" {
  description = "aws cloudfront create-invalidation --distribution-id <this> --paths '/*'"
  value       = module.s3.cloudfront_distribution_id
}

output "rds_writer_endpoint" {
  description = "Run db-init.sql against this endpoint once after first apply."
  value       = module.rds.writer_endpoint
}

output "data_bucket_name" {
  description = "Raw transactions + training data bucket."
  value       = module.s3.data_bucket_id
}

output "audit_bucket_name" {
  description = "AI outputs + audit logs bucket."
  value       = module.s3.audit_bucket_id
}
