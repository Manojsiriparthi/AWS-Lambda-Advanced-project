locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "sqs"
    ManagedBy   = "terraform"
  })
}

###############################################################################
# KMS KEY - dedicated CMK for queue message encryption
#
# Cost: ~$1/mo per key + negligible per-request charges.
# Security: S3 event bodies (which include S3 keys + bucket names) are
# encrypted at rest in SQS. Only the tx-processor role can decrypt.
# KMS auto-rotation: yearly (90-day minimum).
###############################################################################

resource "aws_kms_key" "sqs" {
  description             = "FraudLens SQS queue encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  rotation_period_in_days = 365

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "KeyAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid    = "AllowS3ServiceUse"
        Effect = "Allow"
        Principal = { Service = "s3.amazonaws.com" }
        Action   = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource = "*"
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_kms_alias" "sqs" {
  name          = "alias/${var.name_prefix}-sqs"
  target_key_id = aws_kms_key.sqs.key_id
}

###############################################################################
# DEAD-LETTER QUEUE
#
# Messages land here after max_receive_count failed attempts (default 3).
# 14-day retention: nothing silently lost. Short visibility: a human or
# dlq-handler Lambda inspects quickly.
###############################################################################

resource "aws_sqs_queue" "dlq" {
  name                              = "${var.name_prefix}-tx-dlq"
  message_retention_seconds         = 1209600
  visibility_timeout_seconds        = 60
  sqs_managed_sse_enabled           = false
  kms_master_key_id                 = aws_kms_key.sqs.id

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-tx-dlq" })
}

###############################################################################
# PROCESSING QUEUE
#
# COST: SSE-KMS not SSE-SQS — the dedicated key lets us grant decrypt only
# to the tx-processor role (least privilege), which SSE-SQS cannot do.
#
# receive_wait_time_seconds = 20: long polling — the event source mapping
# on the Lambda side also long-polls; this confirms the queue default.
#
# TIMING:
#   visibility_timeout (300s) > tx-processor timeout (120s)
#   so a slow Bedrock call never causes double-processing.
#
# max_receive_count = 3: transient Bedrock throttles get 2 retries before
# DLQ. The Lambda's reserved_concurrency (10) means at most 10 messages
# in-flight at once — well within RDS Proxy connection limits.
###############################################################################

resource "aws_sqs_queue" "processing" {
  name                       = "${var.name_prefix}-tx-queue"
  visibility_timeout_seconds = var.visibility_timeout_seconds
  message_retention_seconds  = var.message_retention_seconds
  receive_wait_time_seconds  = 20
  sqs_managed_sse_enabled    = false
  kms_master_key_id          = aws_kms_key.sqs.id

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-tx-queue" })
}

###############################################################################
# QUEUE ACCESS POLICY
#
# Only the data bucket's S3 service principal may send messages (SourceArn
# pinned to our exact bucket). Every other principal is implicitly denied.
# Receives/deletes are IAM-only (tx-processor role).
###############################################################################

resource "aws_sqs_queue_policy" "s3_send" {
  count     = var.data_bucket_arn != "" ? 1 : 0
  queue_url = aws_sqs_queue.processing.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowS3EventDelivery"
        Effect    = "Allow"
        Principal = { Service = "s3.amazonaws.com" }
        Action    = "sqs:SendMessage"
        Resource  = aws_sqs_queue.processing.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = var.data_bucket_arn
          }
        }
      }
    ]
  })
}

###############################################################################
# S3 EVENT NOTIFICATION (Option A: one file per transaction)
#
# Fires for every .json uploaded under raw-transactions/
# Each event = one SQS message = one tx-processor invocation.
###############################################################################

resource "aws_s3_bucket_notification" "raw" {
  count  = var.data_bucket_id != "" ? 1 : 0
  bucket = var.data_bucket_id

  queue {
    queue_arn     = aws_sqs_queue.processing.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "raw-transactions/"
    filter_suffix = ".json"
  }

  depends_on = [aws_sqs_queue_policy.s3_send]
}
