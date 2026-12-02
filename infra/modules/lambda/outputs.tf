###############################################################################
# Lambda module outputs - what env wiring and the api-gateway module need.
###############################################################################

output "function_name" {
  description = "Lambda function name (metrics, dashboards, manual invoke)."
  value       = aws_lambda_function.api_query.function_name
}

output "function_arn" {
  description = "UNQUALIFIED function ARN (policy targets, tracing)."
  value       = aws_lambda_function.api_query.arn
}

output "alias_arn" {
  description = "QUALIFIED live-alias ARN - use as the api-gateway integration_uri."
  value       = aws_lambda_alias.live.arn
}

output "published_version" {
  description = "Immutable version the live alias currently serves."
  value       = aws_lambda_alias.live.function_version
}

output "role_arn" {
  description = "Execution role ARN (narrow: one secret + own log group)."
  value       = aws_iam_role.api_query.arn
}

output "log_group_name" {
  description = "Structured JSON log group for this function."
  value       = aws_cloudwatch_log_group.api_query.name
}

output "action_function_name" {
  description = "api-action Lambda function name."
  value       = aws_lambda_function.api_action.function_name
}

output "action_alias_arn" {
  description = "Live alias ARN for api-action - API Gateway integration_uri."
  value       = aws_lambda_alias.action_live.arn
}

output "alarm_topic_arn" {
  description = "SNS topic that receives the three function alarms."
  value       = aws_sns_topic.alarms.arn
}

output "processor_function_name" {
  description = "tx-processor Lambda function name."
  value       = aws_lambda_function.tx_processor.function_name
}

output "processor_alias_arn" {
  description = "Live alias ARN for tx-processor."
  value       = aws_lambda_alias.processor_live.arn
}

output "dlq_handler_function_name" {
  description = "dlq-handler Lambda function name."
  value       = aws_lambda_function.dlq_handler.function_name
}

output "processor_alarm_topic_arn" {
  description = "SNS topic for tx-processor + DLQ alarms."
  value       = aws_sns_topic.processor_alarms.arn
}

output "trainer_function_name" {
  description = "trainer Lambda function name."
  value       = aws_lambda_function.trainer.function_name
}

output "tx_processor_role_arn" {
  description = "tx-processor execution role ARN (bedrock module attaches model policies here)."
  value       = aws_iam_role.tx_processor.arn
}

output "trainer_role_arn" {
  description = "trainer execution role ARN (bedrock module attaches embed-model policy here)."
  value       = aws_iam_role.trainer.arn
}
