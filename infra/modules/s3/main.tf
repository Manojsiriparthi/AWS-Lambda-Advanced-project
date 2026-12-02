locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "s3"
    ManagedBy   = "terraform"
  })
}

###############################################################################
# 1. DATA BUCKET - raw transactions + training data (frequently accessed)
#
# Access model (least privilege):
#   - PUBLIC ACCESS: fully blocked. No bucket policy. Nobody but IAM roles.
#   - dispatcher Lambda: s3:GetObject on raw-transactions/*        (iam module)
#   - tx-processor:     s3:PutObject on audit + GetObject training (iam module)
#   - trainer Lambda:   s3:GetObject on training-data/*             (iam module)
#   - web admins:       upload via presigned URLs issued by an API  (later)
#
# Storage class starts at Standard (pipeline reads it constantly), ages to
# Standard-IA then Glacier-IR so a year of history costs cents.
#
# Prefixes:
#   raw-transactions/  - simulated batches from the web UI
#   training-data/     - curated samples for the daily trainer
###############################################################################

resource "aws_s3_bucket" "data" {
  bucket        = "${var.name_prefix}-data"
  force_destroy = var.force_destroy

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-data" })
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket = aws_s3_bucket.data.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_ownership_controls" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    id     = "raw-transactions-tiering"
    status = "Enabled"

    filter {
      prefix = "raw-transactions/"
    }

    transition {
      days          = var.raw_ia_after_days
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = var.raw_glacier_after_days
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = var.raw_expire_after_days
    }
  }

  rule {
    id     = "training-data-expire"
    status = "Enabled"

    filter {
      prefix = "training-data/"
    }

    expiration {
      days = 730
    }
  }
}

# Access logging for the data bucket goes to the audit bucket.
# depends_on: the delivery policy must exist before logging starts,
# or S3 silently drops the first logs.
resource "aws_s3_bucket_logging" "data" {
  bucket        = aws_s3_bucket.data.id
  target_bucket = aws_s3_bucket.audit.id
  target_prefix = "access-logs/data-bucket/"

  depends_on = [aws_s3_bucket_policy.audit_log_delivery]
}

###############################################################################
# 2. AUDIT BUCKET - AI outputs, decision logs, access logs
#
# Access model (least privilege):
#   - PUBLIC ACCESS: fully blocked. No public anything.
#   - tx-processor Lambda: s3:PutObject (write AI decisions)     (iam module)
#   - analyst roles:      s3:GetObject (READ ONLY, via IAM)      (iam module)
#
# Versioning ON (immutable audit trail), objects tier to Glacier after
# 3 months, retained 7 years. The S3 log-delivery service is the ONLY
# external principal allowed to write, and only into access-logs/*.
###############################################################################

resource "aws_s3_bucket" "audit" {
  bucket        = "${var.name_prefix}-audit"
  force_destroy = var.force_destroy

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-audit" })
}

resource "aws_s3_bucket_versioning" "audit" {
  bucket = aws_s3_bucket.audit.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "audit" {
  bucket = aws_s3_bucket.audit.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_ownership_controls" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    id     = "audit-tiering"
    status = "Enabled"

    filter {}

    transition {
      days          = var.audit_glacier_after_days
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = var.audit_expire_after_days
    }
  }

  rule {
    id     = "audit-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 365
    }
  }
}

resource "aws_s3_bucket_logging" "audit" {
  bucket        = aws_s3_bucket.audit.id
  target_bucket = aws_s3_bucket.audit.id
  target_prefix = "access-logs/audit-bucket/"

  depends_on = [aws_s3_bucket_policy.audit_log_delivery]
}

# Sole external grant: the S3 log-delivery service writing server access
# logs. Scoped by SourceArn so only OUR buckets can log into here.
resource "aws_s3_bucket_policy" "audit_log_delivery" {
  bucket = aws_s3_bucket.audit.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "S3ServerAccessLogsPolicy"
        Effect    = "Allow"
        Principal = { Service = "logging.s3.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.audit.arn}/access-logs/*"
        Condition = {
          ArnLike = {
            "aws:SourceArn" = [
              aws_s3_bucket.audit.arn,
              aws_s3_bucket.data.arn,
              aws_s3_bucket.web.arn,
              aws_s3_bucket.web_dr.arn,
            ]
          }
        }
      }
    ]
  })
}

###############################################################################
# 3. WEB BUCKET (primary region) - React build, served ONLY via CloudFront
#
# Access model:
#   - PUBLIC ACCESS: fully blocked. Not even CloudFront is "public" -
#     it signs requests with Origin Access Control, and the bucket policy
#     below only accepts that signature FROM OUR DISTRIBUTION.
#   - deploys: IAM admin / CI role with s3:PutObject            (iam module)
#
# CloudFront uses the bucket's REST endpoint (not website hosting),
# so there is no website configuration at all.
###############################################################################

resource "aws_s3_bucket" "web" {
  bucket        = "${var.name_prefix}-web"
  force_destroy = var.force_destroy

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-web" })
}

resource "aws_s3_bucket_versioning" "web" {
  bucket = aws_s3_bucket.web.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "web" {
  bucket = aws_s3_bucket.web.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "web" {
  bucket = aws_s3_bucket.web.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_ownership_controls" "web" {
  bucket = aws_s3_bucket.web.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "web" {
  bucket = aws_s3_bucket.web.id

  rule {
    id     = "old-versions-cleanup"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.web_noncurrent_expire_days
    }
  }
}

resource "aws_s3_bucket_logging" "web" {
  bucket        = aws_s3_bucket.web.id
  target_bucket = aws_s3_bucket.audit.id
  target_prefix = "access-logs/web-bucket/"

  depends_on = [aws_s3_bucket_policy.audit_log_delivery]
}

# Grant ONLY our CloudFront distribution (via OAC) read access.
# Everyone else gets a 403 even if they know the bucket name.
resource "aws_s3_bucket_policy" "web_oac" {
  bucket = aws_s3_bucket.web.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudFrontServicePrincipalRead"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.web.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.web.arn
          }
        }
      }
    ]
  })
}

###############################################################################
# 4. WEB DR BUCKET (second region) - replica target, same private model
###############################################################################

resource "aws_s3_bucket" "web_dr" {
  provider      = aws.dr
  bucket        = "${var.name_prefix}-web-dr"
  force_destroy = var.force_destroy

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-web-dr" })
}

resource "aws_s3_bucket_versioning" "web_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.web_dr.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "web_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.web_dr.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "web_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.web_dr.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_ownership_controls" "web_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.web_dr.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# NOTE: the DR-region bucket cannot log into the us-east-1 audit bucket -
# S3 server access logging requires the target in the same region as the
# source. A DR-region audit bucket can be added later if needed; for now
# DR access is visible only via CloudTrail (region-global event history).

resource "aws_s3_bucket_policy" "web_dr_oac" {
  provider = aws.dr
  bucket   = aws_s3_bucket.web_dr.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudFrontServicePrincipalRead"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.web_dr.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = aws_cloudfront_distribution.web.arn
          }
        }
      }
    ]
  })
}

###############################################################################
# CROSS-REGION REPLICATION (web -> web-dr)
#
# IAM role S3 assumes to copy objects, scoped to exactly these two buckets
# and the replication actions. Owned here (both ARNs are module-internal);
# the final iam-hardening module leaves it alone.
###############################################################################

resource "aws_iam_role" "replication" {
  name = "${var.name_prefix}-s3-replication-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_policy" "replication" {
  name = "${var.name_prefix}-s3-replication-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SourceBucketRead"
        Effect = "Allow"
        Action = [
          "s3:GetReplicationConfiguration",
          "s3:ListBucket",
        ]
        Resource = [aws_s3_bucket.web.arn]
      },
      {
        Sid    = "SourceObjectRead"
        Effect = "Allow"
        Action = [
          "s3:GetObjectVersionForReplication",
          "s3:GetObjectVersionAcl",
          "s3:GetObjectVersionTagging",
        ]
        Resource = ["${aws_s3_bucket.web.arn}/*"]
      },
      {
        Sid    = "DestinationWrite"
        Effect = "Allow"
        Action = [
          "s3:ReplicateDelete",
          "s3:ReplicateObject",
          "s3:ReplicateTags",
        ]
        Resource = ["${aws_s3_bucket.web_dr.arn}/*"]
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "replication" {
  role       = aws_iam_role.replication.name
  policy_arn = aws_iam_policy.replication.arn
}

resource "aws_s3_bucket_replication_configuration" "web" {
  depends_on = [
    aws_s3_bucket_versioning.web,
    aws_s3_bucket_versioning.web_dr,
    aws_iam_role_policy_attachment.replication,
  ]

  role   = aws_iam_role.replication.arn
  bucket = aws_s3_bucket.web.id

  rule {
    id     = "replicate-everything"
    status = "Enabled"

    filter {}

    delete_marker_replication {
      status = "Enabled"
    }

    destination {
      bucket        = aws_s3_bucket.web_dr.arn
      storage_class = "STANDARD"
    }
  }
}

###############################################################################
# CLOUDFRONT - OAC + origin failover (primary us-east-1, DR us-west-2)
#
# No public S3 anywhere:
#   - requests reach CloudFront at one *.cloudfront.net URL
#   - CloudFront signs each origin request via Origin Access Control
#   - buckets accept ONLY signed requests from OUR distribution ARN
#   - on 4xx/5xx/timeout CloudFront fails over to the DR bucket
#   - users never see a region outage, DNS never changes
#
# SPA behavior: S3 REST endpoints return 403/404 for deep links because
# there is no real object - mapped to index.html (200) so React Router
# handles the path client-side.
###############################################################################

resource "aws_cloudfront_origin_access_control" "web" {
  name                              = "${var.name_prefix}-web-oac"
  description                       = "OAC for FraudLens frontend buckets (primary + DR)"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "web" {
  enabled             = true
  comment             = "FraudLens frontend - private S3 via OAC with cross-region failover"
  is_ipv6_enabled     = true
  default_root_object = "index.html"

  origin {
    origin_id                = "web-primary"
    domain_name              = aws_s3_bucket.web.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.web.id
  }

  origin {
    origin_id                = "web-dr"
    domain_name              = aws_s3_bucket.web_dr.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.web.id
  }

  origin_group {
    origin_id = "web-failover-group"

    member {
      origin_id = "web-primary"
    }

    member {
      origin_id = "web-dr"
    }

    failover_criteria {
      status_codes = [403, 404, 500, 502, 503, 504]
    }
  }

  default_cache_behavior {
    target_origin_id       = "web-failover-group"
    viewer_protocol_policy = "redirect-to-https"

    allowed_methods = ["GET", "HEAD", "OPTIONS"]
    cached_methods  = ["GET", "HEAD"]

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    min_ttl     = 0
    default_ttl = 300
    max_ttl     = 86400
  }

  custom_error_response {
    error_code            = 403
    error_caching_min_ttl = 60
    response_code         = 200
    response_page_path    = "/index.html"
  }

  custom_error_response {
    error_code            = 404
    error_caching_min_ttl = 60
    response_code         = 200
    response_page_path    = "/index.html"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = local.common_tags
}
