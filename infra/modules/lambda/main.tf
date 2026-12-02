locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "lambda"
    ManagedBy   = "terraform"
  })

  function_name = "${var.name_prefix}-api-query"
}

###############################################################################
# PACKAGING
#
# Source: lambdas/api_query/pkg/ (handler + shared db module + vendored
# pure-python driver pg8000 - installed by the build script).
###############################################################################

data "archive_file" "zip" {
  type        = "zip"
  source_dir  = "${var.source_root}/api_query/pkg"
  output_path = "${var.source_root}/api_query/build.zip"
}

###############################################################################
# EXECUTION ROLE
#
# Narrowed for a read-only API function even in placeholder mode:
#   - read the ONE database secret
#   - write its OWN log group
#   - VPC access (ENI) comes from the managed policy
# No S3, no SQS, no Bedrock - this function has no business with them.
###############################################################################

resource "aws_iam_role" "api_query" {
  name = "${var.name_prefix}-api-query-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "api-query-role" })
}

resource "aws_iam_role_policy_attachment" "basic" {
  role       = aws_iam_role.api_query.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "least" {
  name = "${var.name_prefix}-api-query-policy"
  role = aws_iam_role.api_query.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadDatabaseSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.rds_master_secret_arn]
      },
      {
        Sid      = "DecryptDatabaseSecret"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [var.db_secret_kms_key_arn]
      },
      {
        Sid      = "WriteOwnLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.api_query.arn}:*"]
      },
      {
        Sid      = "WriteXRayTraces"
        Effect   = "Allow"
        Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
        Resource = ["*"]
      }
    ]
  })
}

###############################################################################
# LOG GROUP - created BEFORE the function so Lambda never auto-creates
# an infinite-retention default group.
###############################################################################

resource "aws_cloudwatch_log_group" "api_query" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

###############################################################################
# THE FUNCTION - published versioned
#
# publish = true: every code change produces a NEW immutable version.
# Traffic goes through the ALIAS (below), never $LATEST, so a bad deploy
# can be rolled back by repointing the alias to the previous version.
#
# Runtime python3.13, JSON structured logging, X-Ray active tracing,
# runs in the private app tier, DB via the RDS Proxy only.
###############################################################################

resource "aws_lambda_function" "api_query" {
  function_name = local.function_name
  role          = aws_iam_role.api_query.arn

  filename         = data.archive_file.zip.output_path
  source_code_hash = data.archive_file.zip.output_base64sha256
  runtime          = "python3.13"
  handler          = "handler.handler"

  memory_size                    = var.memory_mb
  timeout                        = var.timeout_seconds
  publish                        = true
  reserved_concurrent_executions = var.reserved_concurrency

  vpc_config {
    subnet_ids         = var.private_app_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      DB_PROXY_HOST  = var.rds_proxy_endpoint
      DB_NAME        = var.db_name
      DB_SECRET_ARN  = var.rds_master_secret_arn
      ALLOWED_ORIGIN = var.allowed_origin
      ENVIRONMENT    = var.environment
    }
  }

  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.api_query.name
  }

  depends_on = [
    aws_iam_role_policy_attachment.basic,
    aws_iam_role_policy.least,
    aws_cloudwatch_log_group.api_query,
  ]
}

###############################################################################
# ALIAS - 'live'
#
# The API Gateway integration points at arn:...:function:<name>:live.
# Deploy = bump version + move alias; rollback = alias back one version.
# Zero downtime, no API change.
###############################################################################

resource "aws_lambda_alias" "live" {
  name             = var.alias_name
  description      = "Production traffic (sync API read path)"
  function_name    = aws_lambda_function.api_query.function_name
  function_version = aws_lambda_function.api_query.version
}

###############################################################################
# CONCURRENCY
#
# Reserved 5: this function can NEVER eat the account budget, and RDS
# behind the proxy never sees more than 5 parallel readers. Spikes queue
# at API Gateway instead of melting the database.
###############################################################################

###############################################################################
# MONITORING - SNS topic + three alarms on the alias's metrics
#
# Errors      > 1 in 5 minutes  -> 5xx visible to users
# Duration    p95 > 8s alarm   -> close to the 9s timeout
# Throttles   > 0              -> concurrency ceiling hit (capacity signal)
###############################################################################

resource "aws_sns_topic" "alarms" {
  name         = "${var.name_prefix}-api-query-alarms"
  display_name = "FraudLens api-query alarms"

  tags = local.common_tags
}

resource "aws_sns_topic_subscription" "email" {
  count = var.alarm_email != "" ? 1 : 0

  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "errors" {
  alarm_name          = "${local.function_name}-errors"
  alarm_description   = "API read path returning errors"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.api_query.function_name
    Resource     = aws_lambda_alias.live.arn
  }

  alarm_actions = [aws_sns_topic.alarms.arn]
  ok_actions    = [aws_sns_topic.alarms.arn]

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "duration" {
  alarm_name          = "${local.function_name}-latency-p95"
  alarm_description   = "p95 latency approaching the API timeout"
  namespace           = "AWS/Lambda"
  metric_name         = "Duration"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = 8000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.api_query.function_name
    Resource     = aws_lambda_alias.live.arn
  }

  alarm_actions = [aws_sns_topic.alarms.arn]

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "throttles" {
  alarm_name          = "${local.function_name}-throttles"
  alarm_description   = "Reserved concurrency ceiling reached"
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.api_query.function_name
    Resource     = aws_lambda_alias.live.arn
  }

  alarm_actions = [aws_sns_topic.alarms.arn]

  tags = local.common_tags
}

###############################################################################
# API GATEWAY INVOKE PERMISSION - alias-scoped
#
# Only API Gateway, only from the invoking API's execution ARN, only the
# live ALIAS. Direct function-ARN or other-alias calls are denied - so
# a test version published by mistake cannot serve traffic.
###############################################################################

###############################################################################
# API-ACTION FUNCTION
#
# Admin-only sync Lambda: approve/reject a PENDING transaction.
# Two independent auth checks:
#   1. API Gateway JWT authorizer (token valid + correct pool/client)
#   2. This function's handler verifies cognito:groups = fraudlens-admins
#
# IAM: same read pattern as api-query PLUS s3:PutObject on the data bucket
# for the inject route (batch upload). No other permissions.
###############################################################################

locals {
  action_name = "${var.name_prefix}-api-action"
}

data "archive_file" "action_zip" {
  type        = "zip"
  source_dir  = "${var.source_root}/api_action/pkg"
  output_path = "${var.source_root}/api_action/build.zip"
}

resource "aws_cloudwatch_log_group" "api_action" {
  name              = "/aws/lambda/${local.action_name}"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

resource "aws_iam_role" "api_action" {
  name = "${var.name_prefix}-api-action-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "api-action-role" })
}

resource "aws_iam_role_policy_attachment" "action_basic" {
  role       = aws_iam_role.api_action.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "action_least" {
  name = "${var.name_prefix}-api-action-policy"
  role = aws_iam_role.api_action.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadDatabaseSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.rds_master_secret_arn]
      },
      {
        Sid      = "DecryptDatabaseSecret"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [var.db_secret_kms_key_arn]
      },
      {
        Sid      = "PutRawBatch"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${var.data_bucket_arn}/raw-transactions/*"]
      },
      {
        Sid      = "WriteOwnLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.api_action.arn}:*"]
      },
      {
        Sid      = "WriteXRayTraces"
        Effect   = "Allow"
        Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
        Resource = ["*"]
      }
    ]
  })
}

resource "aws_lambda_function" "api_action" {
  function_name = local.action_name
  role          = aws_iam_role.api_action.arn

  filename         = data.archive_file.action_zip.output_path
  source_code_hash = data.archive_file.action_zip.output_base64sha256
  runtime          = "python3.13"
  handler          = "handler.handler"

  memory_size                    = var.memory_mb
  timeout                        = 20
  publish                        = true
  reserved_concurrent_executions = var.reserved_concurrency

  vpc_config {
    subnet_ids         = var.private_app_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      DB_PROXY_HOST  = var.rds_proxy_endpoint
      DB_NAME        = var.db_name
      DB_SECRET_ARN  = var.rds_master_secret_arn
      DATA_BUCKET    = var.data_bucket_name
      ALLOWED_ORIGIN = var.allowed_origin
      ENVIRONMENT    = var.environment
    }
  }

  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.api_action.name
  }

  depends_on = [
    aws_iam_role_policy_attachment.action_basic,
    aws_iam_role_policy.action_least,
    aws_cloudwatch_log_group.api_action,
  ]
}

resource "aws_lambda_alias" "action_live" {
  name             = var.alias_name
  description      = "Production traffic (admin decision + inject)"
  function_name    = aws_lambda_function.api_action.function_name
  function_version = aws_lambda_function.api_action.version
}

###############################################################################
# TX-PROCESSOR FUNCTION (Option A: one SQS message = one S3 file = one txn)
#
# Trigger: SQS event source mapping (batch 1 per message, partial failures)
# Job    : read txn from S3, embed via Titan, score via Nova Pro, write RDS
#
# IAM (least privilege):
#   - read the one transaction file from data bucket
#   - write audit output to audit bucket
#   - read the DB secret + decrypt with the KMS key
#   - call Bedrock models (Titan embed + Nova Pro) — resource * is required
#     because Bedrock ARN format does not support per-model IAM narrowing
###############################################################################

locals {
  processor_name = "${var.name_prefix}-tx-processor"
}

data "archive_file" "processor_zip" {
  type        = "zip"
  source_dir  = "${var.source_root}/tx_processor/pkg"
  output_path = "${var.source_root}/tx_processor/build.zip"
}

resource "aws_cloudwatch_log_group" "tx_processor" {
  name              = "/aws/lambda/${local.processor_name}"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

resource "aws_iam_role" "tx_processor" {
  name = "${var.name_prefix}-tx-processor-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "tx-processor-role" })
}

resource "aws_iam_role_policy_attachment" "processor_basic" {
  role       = aws_iam_role.tx_processor.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "processor_least" {
  name = "${var.name_prefix}-tx-processor-policy"
  role = aws_iam_role.tx_processor.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadRawTransaction"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = ["${var.data_bucket_arn}/raw-transactions/*"]
      },
      {
        Sid      = "WriteAuditLog"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${var.audit_bucket_arn}/ai-outputs/*"]
      },
      {
        Sid      = "ReadDatabaseSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.rds_master_secret_arn]
      },
      {
        Sid      = "DecryptDatabaseSecret"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [var.db_secret_kms_key_arn]
      },
      {
        Sid    = "ConsumeSQS"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:ChangeMessageVisibility",
        ]
        Resource = [var.sqs_queue_arn]
      },
      {
        Sid      = "DecryptSQSMessages"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [var.sqs_kms_key_arn]
      },
      {
        Sid      = "InvokeBedrockModels"
        Effect   = "Allow"
        Action   = ["bedrock:InvokeModel"]
        Resource = ["*"]
      },
      {
        Sid      = "WriteOwnLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.tx_processor.arn}:*"]
      },
      {
        Sid      = "WriteXRayTraces"
        Effect   = "Allow"
        Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
        Resource = ["*"]
      }
    ]
  })
}

resource "aws_lambda_function" "tx_processor" {
  function_name = local.processor_name
  role          = aws_iam_role.tx_processor.arn

  filename         = data.archive_file.processor_zip.output_path
  source_code_hash = data.archive_file.processor_zip.output_base64sha256
  runtime          = "python3.13"
  handler          = "handler.handler"

  memory_size                    = var.processor_memory_mb
  timeout                        = 120
  publish                        = true
  reserved_concurrent_executions = var.processor_reserved_concurrency

  vpc_config {
    subnet_ids         = var.private_app_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      DB_PROXY_HOST     = var.rds_proxy_endpoint
      DB_NAME           = var.db_name
      DB_SECRET_ARN     = var.rds_master_secret_arn
      AUDIT_BUCKET      = var.audit_bucket_name
      BEDROCK_MODEL     = var.bedrock_model_id
      EMBEDDING_MODEL   = var.bedrock_embedding_model_id
      GUARDRAIL_ID      = var.guardrail_id
      GUARDRAIL_VERSION = var.guardrail_version
      ENVIRONMENT       = var.environment
    }
  }

  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.tx_processor.name
  }

  depends_on = [
    aws_iam_role_policy_attachment.processor_basic,
    aws_iam_role_policy.processor_least,
    aws_cloudwatch_log_group.tx_processor,
  ]
}

resource "aws_lambda_alias" "processor_live" {
  name             = var.alias_name
  description      = "Production traffic (async SQS consumer)"
  function_name    = aws_lambda_function.tx_processor.function_name
  function_version = aws_lambda_function.tx_processor.version
}

resource "aws_lambda_function_event_invoke_config" "tx_processor" {
  function_name                = aws_lambda_function.tx_processor.function_name
  maximum_retry_attempts       = 0
  maximum_event_age_in_seconds = 300
}

resource "aws_lambda_event_source_mapping" "sqs" {
  event_source_arn = var.sqs_queue_arn
  function_name    = aws_lambda_alias.processor_live.arn
  enabled          = true

  batch_size                         = 1
  maximum_batching_window_in_seconds = 0
  function_response_types            = ["ReportBatchItemFailures"]
}

###############################################################################
# TX-PROCESSOR MONITORING - 3 alarms on the alias metrics
#
# Errors     > 0  -> any failure reaching Bedrock or RDS
# Duration   p95 > 100s -> approaching 120s timeout
# Throttles  > 0  -> reserved_concurrency=10 ceiling hit
###############################################################################

resource "aws_sns_topic" "processor_alarms" {
  name         = "${var.name_prefix}-tx-processor-alarms"
  display_name = "FraudLens tx-processor alarms"

  tags = local.common_tags
}

resource "aws_sns_topic_subscription" "processor_email" {
  count     = var.alarm_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.processor_alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "processor_errors" {
  alarm_name          = "${local.processor_name}-errors"
  alarm_description   = "tx-processor Lambda returning errors (Bedrock/RDS failure)"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.tx_processor.function_name
    Resource     = aws_lambda_alias.processor_live.arn
  }

  alarm_actions = [aws_sns_topic.processor_alarms.arn]
  ok_actions    = [aws_sns_topic.processor_alarms.arn]

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "processor_duration" {
  alarm_name          = "${local.processor_name}-latency-p95"
  alarm_description   = "p95 duration approaching 120s timeout (Bedrock slow)"
  namespace           = "AWS/Lambda"
  metric_name         = "Duration"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = 100000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.tx_processor.function_name
    Resource     = aws_lambda_alias.processor_live.arn
  }

  alarm_actions = [aws_sns_topic.processor_alarms.arn]

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "processor_throttles" {
  alarm_name          = "${local.processor_name}-throttles"
  alarm_description   = "Reserved concurrency ceiling hit (increase if needed)"
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.tx_processor.function_name
    Resource     = aws_lambda_alias.processor_live.arn
  }

  alarm_actions = [aws_sns_topic.processor_alarms.arn]

  tags = local.common_tags
}

###############################################################################
# DLQ DEPTH ALARM - fires when any message lands in the DLQ
# Wired to the same processor alarm topic for now.
###############################################################################

resource "aws_cloudwatch_metric_alarm" "dlq_depth" {
  alarm_name          = "${var.name_prefix}-dlq-not-empty"
  alarm_description   = "Messages in DLQ - tx-processor failed after 3 retries"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = "${var.name_prefix}-tx-dlq"
  }

  alarm_actions = [aws_sns_topic.processor_alarms.arn]

  tags = local.common_tags
}

###############################################################################
# DLQ-HANDLER FUNCTION
#
# Trigger: SQS DLQ (batch 5, partial-batch responses)
# Job    : writes FAILED row to RDS + audit log to S3
#
# IAM (least privilege):
#   - read the failed transaction file from data bucket (best-effort)
#   - write FAILED audit to audit bucket
#   - read DB secret + KMS decrypt
#   - consume from DLQ only
###############################################################################

locals {
  dlq_handler_name = "${var.name_prefix}-dlq-handler"
}

data "archive_file" "dlq_zip" {
  type        = "zip"
  source_dir  = "${var.source_root}/dlq_handler/pkg"
  output_path = "${var.source_root}/dlq_handler/build.zip"
}

resource "aws_cloudwatch_log_group" "dlq_handler" {
  name              = "/aws/lambda/${local.dlq_handler_name}"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

resource "aws_iam_role" "dlq_handler" {
  name = "${var.name_prefix}-dlq-handler-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "dlq-handler-role" })
}

resource "aws_iam_role_policy_attachment" "dlq_basic" {
  role       = aws_iam_role.dlq_handler.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "dlq_least" {
  name = "${var.name_prefix}-dlq-handler-policy"
  role = aws_iam_role.dlq_handler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadFailedTransactionFile"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = ["${var.data_bucket_arn}/raw-transactions/*"]
      },
      {
        Sid      = "WriteFailureAudit"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${var.audit_bucket_arn}/dlq-failures/*"]
      },
      {
        Sid      = "ReadDatabaseSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.rds_master_secret_arn]
      },
      {
        Sid      = "DecryptSecrets"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [var.db_secret_kms_key_arn, var.sqs_kms_key_arn]
      },
      {
        Sid    = "ConsumeDLQ"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:ChangeMessageVisibility",
        ]
        Resource = [var.dlq_arn]
      },
      {
        Sid      = "WriteOwnLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.dlq_handler.arn}:*"]
      },
      {
        Sid      = "WriteXRayTraces"
        Effect   = "Allow"
        Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
        Resource = ["*"]
      }
    ]
  })
}

resource "aws_lambda_function" "dlq_handler" {
  function_name = local.dlq_handler_name
  role          = aws_iam_role.dlq_handler.arn

  filename         = data.archive_file.dlq_zip.output_path
  source_code_hash = data.archive_file.dlq_zip.output_base64sha256
  runtime          = "python3.13"
  handler          = "handler.handler"

  memory_size = 256
  timeout     = 60
  publish     = true

  vpc_config {
    subnet_ids         = var.private_app_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      DB_PROXY_HOST = var.rds_proxy_endpoint
      DB_NAME       = var.db_name
      DB_SECRET_ARN = var.rds_master_secret_arn
      AUDIT_BUCKET  = var.audit_bucket_name
      ENVIRONMENT   = var.environment
    }
  }

  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.dlq_handler.name
  }

  depends_on = [
    aws_iam_role_policy_attachment.dlq_basic,
    aws_iam_role_policy.dlq_least,
    aws_cloudwatch_log_group.dlq_handler,
  ]
}

resource "aws_lambda_alias" "dlq_live" {
  name             = var.alias_name
  description      = "Production traffic (DLQ failure handler)"
  function_name    = aws_lambda_function.dlq_handler.function_name
  function_version = aws_lambda_function.dlq_handler.version
}

resource "aws_lambda_event_source_mapping" "dlq" {
  event_source_arn        = var.dlq_arn
  function_name           = aws_lambda_alias.dlq_live.arn
  enabled                 = true
  batch_size              = 5
  function_response_types = ["ReportBatchItemFailures"]
}

###############################################################################
# TRAINER FUNCTION
#
# Trigger: EventBridge daily cron 02:30 UTC
# Job    : read training-data/ from S3, regenerate Titan embeddings,
#          upsert into pgvector, write run summary to audit bucket
#
# IAM (least privilege):
#   - s3:ListBucket + GetObject on data-bucket/training-data/*
#   - s3:PutObject on audit-bucket/training-runs/*
#   - bedrock:InvokeModel (Titan embed only)
#   - read DB secret + KMS decrypt
###############################################################################

locals {
  trainer_name = "${var.name_prefix}-trainer"
}

data "archive_file" "trainer_zip" {
  type        = "zip"
  source_dir  = "${var.source_root}/trainer/pkg"
  output_path = "${var.source_root}/trainer/build.zip"
}

resource "aws_cloudwatch_log_group" "trainer" {
  name              = "/aws/lambda/${local.trainer_name}"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

resource "aws_iam_role" "trainer" {
  name = "${var.name_prefix}-trainer-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = merge(local.common_tags, { Name = "trainer-role" })
}

resource "aws_iam_role_policy_attachment" "trainer_basic" {
  role       = aws_iam_role.trainer.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "trainer_least" {
  name = "${var.name_prefix}-trainer-policy"
  role = aws_iam_role.trainer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListTrainingData"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = [var.data_bucket_arn]
        Condition = {
          StringLike = { "s3:prefix" = ["training-data/*"] }
        }
      },
      {
        Sid      = "ReadTrainingSamples"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = ["${var.data_bucket_arn}/training-data/*"]
      },
      {
        Sid      = "WriteRunSummary"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${var.audit_bucket_arn}/training-runs/*"]
      },
      {
        Sid      = "ReadDatabaseSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.rds_master_secret_arn]
      },
      {
        Sid      = "DecryptSecrets"
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = [var.db_secret_kms_key_arn]
      },
      {
        Sid      = "InvokeTitanEmbed"
        Effect   = "Allow"
        Action   = ["bedrock:InvokeModel"]
        Resource = ["*"]
      },
      {
        Sid      = "WriteOwnLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.trainer.arn}:*"]
      },
      {
        Sid      = "WriteXRayTraces"
        Effect   = "Allow"
        Action   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
        Resource = ["*"]
      }
    ]
  })
}

resource "aws_lambda_function" "trainer" {
  function_name = local.trainer_name
  role          = aws_iam_role.trainer.arn

  filename         = data.archive_file.trainer_zip.output_path
  source_code_hash = data.archive_file.trainer_zip.output_base64sha256
  runtime          = "python3.13"
  handler          = "handler.handler"

  memory_size = 1024
  timeout     = 300
  publish     = true

  vpc_config {
    subnet_ids         = var.private_app_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      DB_PROXY_HOST   = var.rds_proxy_endpoint
      DB_NAME         = var.db_name
      DB_SECRET_ARN   = var.rds_master_secret_arn
      DATA_BUCKET     = var.data_bucket_name
      AUDIT_BUCKET    = var.audit_bucket_name
      EMBEDDING_MODEL = var.bedrock_embedding_model_id
      ENVIRONMENT     = var.environment
    }
  }

  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.trainer.name
  }

  depends_on = [
    aws_iam_role_policy_attachment.trainer_basic,
    aws_iam_role_policy.trainer_least,
    aws_cloudwatch_log_group.trainer,
  ]
}

resource "aws_lambda_alias" "trainer_live" {
  name             = var.alias_name
  description      = "Production trainer (daily cron)"
  function_name    = aws_lambda_function.trainer.function_name
  function_version = aws_lambda_function.trainer.version
}

resource "aws_cloudwatch_event_rule" "daily_training" {
  name                = "${var.name_prefix}-daily-train"
  description         = "Trigger the embedding refresh every day at 02:30 UTC"
  schedule_expression = "cron(30 2 * * ? *)"

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "trainer" {
  rule      = aws_cloudwatch_event_rule.daily_training.name
  target_id = "trainer-lambda"
  arn       = aws_lambda_alias.trainer_live.arn
}

resource "aws_lambda_permission" "trainer_cron" {
  statement_id  = "AllowEventBridgeDailyCron"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_alias.trainer_live.arn
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.daily_training.arn
}

resource "aws_cloudwatch_metric_alarm" "trainer_errors" {
  alarm_name          = "${local.trainer_name}-errors"
  alarm_description   = "Daily training run failed"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 86400
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.trainer.function_name
    Resource     = aws_lambda_alias.trainer_live.arn
  }

  alarm_actions = [aws_sns_topic.processor_alarms.arn]

  tags = local.common_tags
}
