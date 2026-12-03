locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "apigw"
    ManagedBy   = "terraform"
  })
}

###############################################################################
# HTTP API
#
# disable_execute_api_endpoint is false: the regional endpoint stays on as
# the failover path, but the intended path is same-origin via CloudFront
# (frontend origin /api/* -> this API), which also removes all CORS
# complexity in the browser.
###############################################################################

resource "aws_apigatewayv2_api" "this" {
  name          = "${var.name_prefix}-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = var.allowed_origins
    allow_methods = ["GET", "POST", "OPTIONS"]
    allow_headers = ["authorization", "content-type"]
    max_age       = 3600
  }

  tags = local.common_tags
}

###############################################################################
# COGNITO JWT AUTHORIZER
#
# Identity source: the Authorization header. Issuer and audience are pinned
# to exactly our user pool and SPA client - tokens from anything else are
# rejected at the edge, before any Lambda runs (cost: bad traffic never
# reaches compute).
###############################################################################

resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.this.id
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  name = "${var.name_prefix}-cognito-jwt"

  jwt_configuration {
    issuer   = var.cognito_issuer_url
    audience = [var.cognito_client_id]
  }
}

###############################################################################
# LAMBDA INTEGRATIONS
#
# AWS_PROXY: the Lambda receives the raw request (path, query, body and
# the authenticated JWT claims) and returns the HTTP response.
###############################################################################

resource "aws_apigatewayv2_integration" "query" {
  api_id           = aws_apigatewayv2_api.this.id
  integration_type = "AWS_PROXY"
  integration_uri  = var.api_query_lambda_invoke_arn

  payload_format_version = "2.0"
  timeout_milliseconds   = 10000
}

resource "aws_apigatewayv2_integration" "action" {
  api_id           = aws_apigatewayv2_api.this.id
  integration_type = "AWS_PROXY"
  integration_uri  = var.api_action_lambda_invoke_arn

  payload_format_version = "2.0"
  timeout_milliseconds   = 20000
}

###############################################################################
# LAMBDA INVOKE PERMISSIONS
#
# Scope each grant to the corresponding live alias and this API's execution
# ARN. Keeping the permission with the API avoids a module dependency cycle.
###############################################################################

resource "aws_lambda_permission" "query" {
  statement_id  = "AllowExecutionFromHttpApiLiveAlias"
  action        = "lambda:InvokeFunction"
  function_name = var.api_query_lambda_invoke_arn
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

resource "aws_lambda_permission" "action" {
  statement_id  = "AllowExecutionFromHttpApiActionAlias"
  action        = "lambda:InvokeFunction"
  function_name = var.api_action_lambda_invoke_arn
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

###############################################################################
# AUTHENTICATED ROUTES (read path)
#
# GET /transactions and GET /transactions/{id} and GET /stats all go to the
# api-query Lambda, which reads RDS through the proxy (rds module).
###############################################################################

resource "aws_apigatewayv2_route" "list_transactions" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "GET /transactions"

  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

resource "aws_apigatewayv2_route" "get_transaction" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "GET /transactions/{id}"

  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

resource "aws_apigatewayv2_route" "stats" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "GET /stats"

  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

###############################################################################
# AUTHENTICATED ROUTES - admin writes (api-action Lambda)
###############################################################################

resource "aws_apigatewayv2_route" "decision" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /transactions/{id}/decision"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
  target             = "integrations/${aws_apigatewayv2_integration.action.id}"
}

resource "aws_apigatewayv2_route" "inject" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /inject"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
  target             = "integrations/${aws_apigatewayv2_integration.action.id}"
}

resource "aws_apigatewayv2_route" "options_decision" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "OPTIONS /transactions/{id}/decision"
  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.action.id}"
}

resource "aws_apigatewayv2_route" "options_inject" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "OPTIONS /inject"
  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.action.id}"
}

###############################################################################
# UNAUTHENTICATED ROUTES
#
# GET /health - liveness for uptime checks (no data, no cost target)
# OPTIONS - browser CORS preflight; browsers never send the JWT here,
#           so these MUST be authorization-free. The api-query Lambda
#           short-circuits OPTIONS requests with permissive headers.
###############################################################################

resource "aws_apigatewayv2_route" "health" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "GET /health"

  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

resource "aws_apigatewayv2_route" "options_list" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "OPTIONS /transactions"

  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

resource "aws_apigatewayv2_route" "options_detail" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "OPTIONS /transactions/{id}"

  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

resource "aws_apigatewayv2_route" "options_stats" {
  api_id    = aws_apigatewayv2_api.this.id
  route_key = "OPTIONS /stats"

  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.query.id}"
}

###############################################################################
# STAGE
#
# auto_deploy keeps applies clean; throttle caps abuse; access logs land
# in a short-retention log group (the real audit trail lives in RDS audit
# rows + CloudTrail, not in gateway logs).
###############################################################################

resource "aws_cloudwatch_log_group" "access" {
  name              = "/aws/apigateway/${var.name_prefix}/access"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

resource "aws_apigatewayv2_stage" "this" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.access.arn

    format = jsonencode({
      requestId = "$context.requestId"
      route     = "$context.routeKey"
      status    = "$context.status"
      latency   = "$context.responseLatency"
      sourceIp  = "$context.identity.sourceIp"
    })
  }

  default_route_settings {
    throttling_rate_limit    = var.throttle_rate_per_second
    throttling_burst_limit   = var.throttle_burst_limit
    detailed_metrics_enabled = false
  }

  tags = local.common_tags
}
