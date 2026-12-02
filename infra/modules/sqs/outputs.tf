output "queue_arn" {
  description = "Processing queue ARN - event-source for tx-processor Lambda."
  value       = aws_sqs_queue.processing.arn
}

output "queue_url" {
  description = "Processing queue URL."
  value       = aws_sqs_queue.processing.id
}

output "dlq_arn" {
  description = "Dead-letter queue ARN - event-source for dlq-handler Lambda."
  value       = aws_sqs_queue.dlq.arn
}

output "dlq_url" {
  description = "Dead-letter queue URL."
  value       = aws_sqs_queue.dlq.id
}

output "kms_key_arn" {
  description = "SQS CMK ARN - tx-processor role needs kms:Decrypt on this."
  value       = aws_kms_key.sqs.arn
}

output "queue_name" {
  description = "Processing queue name (for CloudWatch metric dimensions)."
  value       = aws_sqs_queue.processing.name
}

output "dlq_name" {
  description = "Dead-letter queue name (for CloudWatch metric dimensions)."
  value       = aws_sqs_queue.dlq.name
}
