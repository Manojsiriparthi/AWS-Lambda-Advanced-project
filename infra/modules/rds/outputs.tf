###############################################################################
# RDS module outputs - consumed by the lambda module (env vars), the
# observability module (dashboard) and printed for humans after apply.
###############################################################################

output "cluster_arn" {
  description = "Aurora cluster ARN - used in CloudWatch metrics + tag-on-resource permissions."
  value       = aws_rds_cluster.this.arn
}

output "writer_endpoint" {
  description = "Writer endpoint - pipeline writes + db-init SQL runs here."
  value       = aws_rds_cluster.this.endpoint
}

output "reader_endpoint" {
  description = "Reader endpoint - api-query reads (loads spread automatically)."
  value       = aws_rds_cluster.this.reader_endpoint
}

output "proxy_endpoint" {
  description = "RDS Proxy endpoint - THIS is what Lambdas connect to (host for psycopg2)."
  value       = aws_db_proxy.this.endpoint
}

output "proxy_arn" {
  description = "Proxy ARN - IAM policy target for Lambdas connecting to it."
  value       = aws_db_proxy.this.arn
}

output "master_secret_arn" {
  description = "RDS-MANAGED master secret ARN - goes into Lambda IAM policies (secret read) + proxy auth."
  value       = aws_rds_cluster.this.master_user_secret[0].secret_arn
}

output "database_name" {
  description = "Logical database name (fraudlens) - Lambda env var DB_NAME."
  value       = "fraudlens"
}

output "cluster_security_group_id" {
  description = "Cluster SG (reference for debugging the proxy->cluster chain)."
  value       = aws_security_group.cluster.id
}

output "proxy_security_group_id" {
  description = "Proxy SG - the lambda module's SG is the only allowed source."
  value       = aws_security_group.proxy.id
}

output "proxy_role_arn" {
  description = "Role the proxy uses to read its secret (module-owned)."
  value       = aws_iam_role.proxy.arn
}

output "cluster_id" {
  description = "Aurora cluster identifier (for CloudWatch metric dimensions)."
  value       = aws_rds_cluster.this.cluster_identifier
}

output "secrets_kms_key_arn" {
  description = "Dedicated CMK ARN encrypting the RDS-managed master secret."
  value       = aws_kms_key.secrets.arn
}
