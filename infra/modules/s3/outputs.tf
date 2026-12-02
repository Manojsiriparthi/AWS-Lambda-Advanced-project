###############################################################################
# S3 module outputs - consumed by the lambda, sqs and observability modules
# and printed after apply for humans/scripts.
###############################################################################

output "data_bucket_id" {
  description = "Raw transactions + training data bucket name."
  value       = aws_s3_bucket.data.id
}

output "data_bucket_arn" {
  description = "Data bucket ARN - goes into dispatcher/processor IAM policies."
  value       = aws_s3_bucket.data.arn
}

output "audit_bucket_id" {
  description = "Audit / AI-output bucket name."
  value       = aws_s3_bucket.audit.id
}

output "audit_bucket_arn" {
  description = "Audit bucket ARN - goes into tx-processor IAM policies."
  value       = aws_s3_bucket.audit.arn
}

output "web_bucket_id" {
  description = "Primary frontend bucket name - deployment target for web-ui builds."
  value       = aws_s3_bucket.web.id
}

output "web_dr_bucket_id" {
  description = "DR frontend bucket name (second region)."
  value       = aws_s3_bucket.web_dr.id
}

output "cloudfront_domain" {
  description = "The frontend URL - single domain, region-failover behind it."
  value       = aws_cloudfront_distribution.web.domain_name
}

output "cloudfront_distribution_id" {
  description = "Distribution ID - needed to invalidate cache after deploys."
  value       = aws_cloudfront_distribution.web.id
}

output "replication_role_arn" {
  description = "Role S3 uses for web replication (owned by this module)."
  value       = aws_iam_role.replication.arn
}
