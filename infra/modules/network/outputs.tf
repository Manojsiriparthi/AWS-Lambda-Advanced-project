###############################################################################
# Module outputs - everything the other modules (rds, lambda, apigw, ...)
# need to plug into this network.
###############################################################################

output "vpc_id" {
  description = "The VPC everything else attaches to."
  value       = aws_vpc.this.id
}

output "vpc_cidr_block" {
  description = "VPC CIDR, for security group rules that mean 'the whole VPC'."
  value       = var.vpc_cidr
}

output "public_subnet_ids" {
  description = "Public subnet IDs (NAT tier)."
  value       = aws_subnet.public[*].id
}

output "private_app_subnet_ids" {
  description = "Private app subnet IDs - attach Lambda ENIs and the RDS Proxy here."
  value       = aws_subnet.private_app[*].id
}

output "private_data_subnet_ids" {
  description = "Private data subnet IDs - Aurora cluster members go here."
  value       = aws_subnet.private_data[*].id
}

output "availability_zones" {
  description = "The AZs in use, for modules that spread resources (Aurora, endpoints)."
  value       = var.azs
}

output "endpoints_security_group_id" {
  description = "SG that allows 443 from the VPC - reuse for anything calling the interface endpoints."
  value       = aws_security_group.endpoints.id
}

output "nat_gateway_public_ip" {
  description = "EIP of the NAT gateway (blank when NAT disabled) - handy for allow-listing egress."
  value       = var.create_nat_gateway ? aws_eip.nat[0].public_ip : ""
}

output "s3_gateway_endpoint_id" {
  description = "Gateway endpoint for S3 - reference only; routing is already attached."
  value       = aws_vpc_endpoint.s3.id
}

output "sqs_gateway_endpoint_id" {
  description = "Gateway endpoint for SQS - reference only; routing is already attached."
  value       = aws_vpc_endpoint.sqs.id
}

output "app_clients_security_group_id" {
  description = "SG for all Lambda ENIs - referenced by the RDS proxy as the only allowed client."
  value       = aws_security_group.app_clients.id
}
