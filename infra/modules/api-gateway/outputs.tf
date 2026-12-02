###############################################################################
# API Gateway module outputs.
###############################################################################

output "api_endpoint" {
  description = "Invoke URL of the HTTP API - used by CloudFront /api/* origin and web-ui .env."
  value       = aws_apigatewayv2_api.this.api_endpoint
}

output "api_execution_arn" {
  description = "Execution ARN - resource part for Lambda permission grants from this API only."
  value       = aws_apigatewayv2_api.this.execution_arn
}

output "authorizer_id" {
  description = "JWT authorizer reference (debugging route auth config)."
  value       = aws_apigatewayv2_authorizer.cognito.id
}

output "allowed_origins" {
  description = "CORS origins the api Lambdas should return (frontend + localhost)."
  value       = var.allowed_origins
}
