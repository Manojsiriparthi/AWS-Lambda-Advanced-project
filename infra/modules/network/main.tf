###############################################################################
# FraudLens - Network Module
#
# Resources in this file:
#   - 1 VPC (DNS on, private hosted zone)
#   - 9 subnets across 3 AZs, 3 tiers (public / private-app / private-data)
#   - Internet gateway + 1 NAT gateway (egress fallback only)
#   - 3 route tables + associations (data tier has NO internet route)
#   - Security group for interface endpoints (443, VPC-internal only)
#   - 3 FREE gateway endpoints (S3, DynamoDB, SQS)
#   - 8 interface endpoints (~$7/mo each, one ENI per AZ = HA)
#   - Optional REJECT-only VPC flow logs (off by default)
#
# Subnet layout: subnet #N of each tier lives in azs[N] and takes the Nth
# CIDR of that tier's variable. Pairing is positional, no math.
###############################################################################

locals {
  # Tags merged into every resource this module creates.
  common_tags = {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "network"
    ManagedBy   = "terraform"
  }
}

###############################################################################
# VPC
#
# DNS support is required for VPC endpoints; DNS hostnames makes RDS
# writer/reader endpoints resolve inside the VPC.
###############################################################################

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-vpc"
  })
}

###############################################################################
# Subnets
#
# Tier jobs:
#   public       - NAT gateway, future internet-facing LB
#   private-app  - Lambda ENIs, RDS Proxy, interface VPC endpoints
#   private-data - Aurora cluster members only (no internet route)
#
# map_public_ip_on_launch stays false: nothing gets a public IP implicitly.
###############################################################################

resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.this.id
  availability_zone       = var.azs[count.index]
  cidr_block              = var.public_subnet_cidrs[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-public-az${count.index + 1}"
    Tier = "public"
  })
}

resource "aws_subnet" "private_app" {
  count = length(var.private_app_subnet_cidrs)

  vpc_id            = aws_vpc.this.id
  availability_zone = var.azs[count.index]
  cidr_block        = var.private_app_subnet_cidrs[count.index]

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-app-az${count.index + 1}"
    Tier = "private-app"
  })
}

resource "aws_subnet" "private_data" {
  count = length(var.private_data_subnet_cidrs)

  vpc_id            = aws_vpc.this.id
  availability_zone = var.azs[count.index]
  cidr_block        = var.private_data_subnet_cidrs[count.index]

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-data-az${count.index + 1}"
    Tier = "private-data"
  })
}

###############################################################################
# Internet + NAT
#
# ONE NAT gateway in the first public subnet - a cost trade-off. Every
# AWS-critical path (S3, SQS, RDS, Bedrock, Secrets) rides VPC endpoints,
# so losing the NAT only breaks non-AWS egress.
###############################################################################

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-igw"
  })
}

resource "aws_eip" "nat" {
  count  = var.create_nat_gateway ? 1 : 0
  domain = "vpc"

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-nat-eip"
  })
}

resource "aws_nat_gateway" "this" {
  count = var.create_nat_gateway ? 1 : 0

  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public[0].id

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-nat"
  })

  depends_on = [aws_internet_gateway.this]
}

###############################################################################
# Route tables
#
# public  : default route to the internet gateway
# app     : default route to NAT (when enabled); gateway endpoints
#           (prefix-list routes) take precedence over 0.0.0.0/0 for S3/SQS
# data    : NO default route - VPC-internal and endpoint traffic only
###############################################################################

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-rt-public"
  })
}

resource "aws_route_table" "private_app" {
  vpc_id = aws_vpc.this.id

  dynamic "route" {
    for_each = var.create_nat_gateway ? [1] : []

    content {
      cidr_block     = "0.0.0.0/0"
      nat_gateway_id = aws_nat_gateway.this[0].id
    }
  }

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-rt-app"
  })
}

resource "aws_route_table" "private_data" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-rt-data"
  })
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private_app" {
  count          = length(aws_subnet.private_app)
  subnet_id      = aws_subnet.private_app[count.index].id
  route_table_id = aws_route_table.private_app.id
}

resource "aws_route_table_association" "private_data" {
  count          = length(aws_subnet.private_data)
  subnet_id      = aws_subnet.private_data[count.index].id
  route_table_id = aws_route_table.private_data.id
}

###############################################################################
# Interface endpoint security group
#
# Allows 443 from the VPC CIDR only - endpoints are never internet-facing.
###############################################################################

resource "aws_security_group" "endpoints" {
  name        = "${var.name_prefix}-vpc-endpoints-sg"
  description = "TLS ingress for VPC interface endpoints, VPC-internal only"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "HTTPS from inside the VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "All egress (endpoints answer VPC clients)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-endpoints-sg"
  })
}

###############################################################################
# GATEWAY endpoints (FREE, always on)
#
# Attached to both private route tables so traffic to these services goes
# over the AWS backbone instead of the NAT gateway:
#   s3        - dispatcher/processor buckets, training data
#   dynamodb  - reserved for a future idempotency table; free, keep ready
#   sqs       - tx-processor polls the processing queue
###############################################################################

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids = [
    aws_route_table.private_app.id,
    aws_route_table.private_data.id,
  ]

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-s3-gw"
  })
}

resource "aws_vpc_endpoint" "dynamodb" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids = [
    aws_route_table.private_app.id,
    aws_route_table.private_data.id,
  ]

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-dynamodb-gw"
  })
}

resource "aws_vpc_endpoint" "sqs" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.sqs"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private_app[*].id
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-sqs-iface"
  })
}

###############################################################################
# INTERFACE endpoints (~$7/mo each, one ENI per AZ = HA)
#
# Lambdas and RDS Proxy call these APIs entirely on the AWS backbone.
# private_dns_enabled keeps the normal AWS DNS name, so application code
# needs zero changes to use the endpoint.
###############################################################################

resource "aws_vpc_endpoint" "interface" {
  for_each = toset(var.interface_endpoints)

  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private_app[*].id
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-${each.key}-iface"
  })
}

###############################################################################
# VPC flow logs (optional, OFF by default)
#
# REJECT-only captures what the security posture actually blocked -
# high signal, low ingestion cost. The role below is least-privilege:
# write to this log group only.
###############################################################################

resource "aws_iam_role" "flow" {
  count = var.enable_flow_logs ? 1 : 0

  name = "${var.name_prefix}-vpc-flow-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "vpc-flow-logs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "flow" {
  count = var.enable_flow_logs ? 1 : 0

  name = "${var.name_prefix}-vpc-flow-policy"
  role = aws_iam_role.flow[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = "${aws_cloudwatch_log_group.flow[0].arn}:*"
    }]
  })
}

resource "aws_cloudwatch_log_group" "flow" {
  count = var.enable_flow_logs ? 1 : 0

  name              = "/aws/vpc/${var.name_prefix}/flow"
  retention_in_days = 7

  tags = local.common_tags
}

resource "aws_flow_log" "this" {
  count = var.enable_flow_logs ? 1 : 0

  vpc_id               = aws_vpc.this.id
  traffic_type         = "REJECT"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.flow[0].arn
  iam_role_arn         = aws_iam_role.flow[0].arn

  tags = local.common_tags
}

###############################################################################
# APP CLIENT SECURITY GROUP
#
# Empty on purpose: every data-plane compute resource (Lambdas) attaches its
# ENIs with this SG. Other SGs reference IT as their allowed source:
#   rds module  -> proxy SG allows 5432 from this SG
# This breaks the lambda <-> rds module dependency cycle: the SG lives in
# the network layer, both modules just use its ID.
###############################################################################

resource "aws_security_group" "app_clients" {
  name        = "${var.name_prefix}-app-clients-sg"
  description = "Lambda compute tier - no ingress, outbound to VPC endpoints + proxy"
  vpc_id      = aws_vpc.this.id

  # No ingress: Lambdas never accept inbound connections.

  egress {
    description = "To VPC endpoints, RDS Proxy, and (rare) NAT egress"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, var.tags, {
    Name = "${var.name_prefix}-app-clients-sg"
  })
}
