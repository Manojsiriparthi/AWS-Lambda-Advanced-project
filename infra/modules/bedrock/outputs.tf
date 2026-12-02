###############################################################################
# Bedrock module outputs.
###############################################################################

output "guardrail_id" {
  description = "Guardrail ID - pass to bedrock.invoke_model as guardrailIdentifier."
  value       = aws_bedrock_guardrail.fraud_scoring.guardrail_id
}

output "guardrail_arn" {
  description = "Guardrail ARN - scope Lambda bedrock:ApplyGuardrail permission."
  value       = aws_bedrock_guardrail.fraud_scoring.guardrail_arn
}

output "guardrail_version" {
  description = "Guardrail version to use in Lambda env var."
  value       = aws_bedrock_guardrail_version.v1.version
}

output "invocation_log_group" {
  description = "CloudWatch log group for Bedrock invocation logs (GenAI observability)."
  value       = aws_cloudwatch_log_group.invocation.name
}

output "logging_role_arn" {
  description = "Role Bedrock uses to write invocation logs."
  value       = aws_iam_role.logging.arn
}
