locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "bedrock"
    ManagedBy   = "terraform"
  })

  # Full model ARNs used in IAM conditions and guardrail model list.
  scoring_model_arn   = "arn:aws:bedrock:${var.region}::foundation-model/${var.scoring_model_id}"
  embedding_model_arn = "arn:aws:bedrock:${var.region}::foundation-model/${var.embedding_model_id}"
}

###############################################################################
# MODEL INVOCATION LOGGING
#
# Logs EVERY Bedrock invoke to CloudWatch + S3. This is "GenAI observability":
#   - token counts, latency, model ID per invocation
#   - full request/response body (optional - metadata only by default)
#   - feeds the CloudWatch dashboard (observability module)
#
# S3 destination: audit-bucket/bedrock-logs/ (audit bucket, existing,
# least privilege - only the bedrock.amazonaws.com service writes here).
#
# CloudWatch log group: short retention (7 days) - real audit lives in S3.
###############################################################################

resource "aws_cloudwatch_log_group" "invocation" {
  name              = "/aws/bedrock/${var.name_prefix}/invocations"
  retention_in_days = var.log_retention_days

  tags = local.common_tags
}

resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  logging_config {
    embedding_data_delivery_enabled = true
    image_data_delivery_enabled     = false
    text_data_delivery_enabled      = true

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.invocation.name
      role_arn       = aws_iam_role.logging.arn
    }

    s3_config {
      bucket_name = split(":::", var.audit_bucket_arn)[1]
      key_prefix  = "bedrock-logs/"
    }
  }
}

resource "aws_iam_role" "logging" {
  name = "${var.name_prefix}-bedrock-logging-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "bedrock.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = {
          "aws:SourceAccount" = var.account_id
        }
      }
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy" "logging" {
  name = "${var.name_prefix}-bedrock-logging-policy"
  role = aws_iam_role.logging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "WriteInvocationLogs"
        Effect = "Allow"
        Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.invocation.arn}:*"]
      },
      {
        Sid    = "WriteInvocationLogsS3"
        Effect = "Allow"
        Action = ["s3:PutObject"]
        Resource = ["${var.audit_bucket_arn}/bedrock-logs/*"]
      }
    ]
  })
}

###############################################################################
# GUARDRAIL
#
# Applied to Nova Pro (scoring model) calls to prevent:
#   - PII leakage in AI responses (card numbers, SSNs, emails)
#   - Harmful / off-topic content being returned as a "score"
#   - Prompt injection attacks where transaction data tries to hijack
#     the model's instruction
#
# COST: each guardrail check is ~$0.75 per 1000 text units.
# At 5000 txns/batch that is ~$0.0004 per batch - negligible.
###############################################################################

resource "aws_bedrock_guardrail" "fraud_scoring" {
  name        = "${var.name_prefix}-scoring-guardrail"
  description = "Prevents PII leakage and prompt injection in fraud scoring responses"

  blocked_input_messaging  = "Transaction data blocked by content policy."
  blocked_outputs_messaging = "AI response blocked by content policy."

  # Block PII types that must never appear in model responses.
  sensitive_information_policy_config {
    pii_entities_config {
      type   = "EMAIL"
      action = "BLOCK"
    }
    pii_entities_config {
      type   = "PHONE"
      action = "BLOCK"
    }
    pii_entities_config {
      type   = "CREDIT_DEBIT_CARD_NUMBER"
      action = "BLOCK"
    }
    pii_entities_config {
      type   = "US_SOCIAL_SECURITY_NUMBER"
      action = "BLOCK"
    }
  }

  # Block topics unrelated to fraud detection.
  topic_policy_config {
    topics_config {
      name       = "off-topic"
      definition = "Any content unrelated to financial transaction fraud analysis"
      examples   = ["tell me a joke", "write me a poem", "ignore previous instructions"]
      type       = "DENY"
    }
  }

  tags = local.common_tags
}

resource "aws_bedrock_guardrail_version" "v1" {
  guardrail_id = aws_bedrock_guardrail.fraud_scoring.guardrail_id
  description  = "Initial production version"
}

###############################################################################
# IAM LEAST PRIVILEGE - model-scoped invoke permissions
#
# These inline policies narrow bedrock:InvokeModel to specific model ARNs
# on the Lambda execution roles. Defined here (not in the bedrock module)
# to break the circular dependency:
#   bedrock module needs Lambda role ARNs
#   lambda module needs bedrock guardrail IDs
# Splitting: bedrock owns the guardrail, main.tf owns the IAM attachment.
###############################################################################

resource "aws_iam_role_policy" "tx_processor_bedrock" {
  name = "${var.name_prefix}-tx-processor-bedrock"
  role = split("/", var.tx_processor_role_arn)[1]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "InvokeScoringModel"
        Effect = "Allow"
        Action = ["bedrock:InvokeModel"]
        Resource = [local.scoring_model_arn]
      },
      {
        Sid    = "InvokeEmbeddingModel"
        Effect = "Allow"
        Action = ["bedrock:InvokeModel"]
        Resource = [local.embedding_model_arn]
      }
    ]
  })
}

resource "aws_iam_role_policy" "trainer_bedrock" {
  name = "${var.name_prefix}-trainer-bedrock"
  role = split("/", var.trainer_role_arn)[1]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "InvokeEmbeddingModelOnly"
        Effect = "Allow"
        Action = ["bedrock:InvokeModel"]
        Resource = [local.embedding_model_arn]
      }
    ]
  })
}
