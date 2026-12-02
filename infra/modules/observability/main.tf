locals {
  common_tags = merge(var.tags, {
    Project     = "FraudLens"
    Environment = var.environment
    Module      = "observability"
    ManagedBy   = "terraform"
  })
}

###############################################################################
# SNS - single alarm topic, all alarms converge here
###############################################################################

resource "aws_sns_topic" "alarms" {
  name         = "${var.name_prefix}-alarms"
  display_name = "FraudLens all alarms"
  tags         = local.common_tags
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alarm_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

###############################################################################
# LAMBDA ALARMS (10 alarms)
# Errors, p95 duration, throttles for api-query, api-action, tx-processor
###############################################################################

###############################################################################
# LAMBDA ALARMS (10 alarms)
###############################################################################

resource "aws_cloudwatch_metric_alarm" "api_query_errors" {
  alarm_name          = "${var.name_prefix}-api-query-errors"
  alarm_description   = "api-query errors (5xx visible to users)"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.api_query_function_name, Resource = var.api_query_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  ok_actions          = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_query_duration" {
  alarm_name          = "${var.name_prefix}-api-query-duration"
  alarm_description   = "api-query p95 duration approaching 9s timeout"
  namespace           = "AWS/Lambda"
  metric_name         = "Duration"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = 8000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.api_query_function_name, Resource = var.api_query_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_query_throttles" {
  alarm_name          = "${var.name_prefix}-api-query-throttles"
  alarm_description   = "api-query concurrency ceiling hit"
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.api_query_function_name, Resource = var.api_query_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_action_errors" {
  alarm_name          = "${var.name_prefix}-api-action-errors"
  alarm_description   = "api-action errors (admin decision/inject failed)"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.api_action_function_name, Resource = var.api_action_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  ok_actions          = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_action_duration" {
  alarm_name          = "${var.name_prefix}-api-action-duration"
  alarm_description   = "api-action p95 duration approaching 20s timeout"
  namespace           = "AWS/Lambda"
  metric_name         = "Duration"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = 15000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.api_action_function_name, Resource = var.api_action_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "api_action_throttles" {
  alarm_name          = "${var.name_prefix}-api-action-throttles"
  alarm_description   = "api-action concurrency ceiling hit"
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.api_action_function_name, Resource = var.api_action_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "tx_processor_errors" {
  alarm_name          = "${var.name_prefix}-tx-processor-errors"
  alarm_description   = "tx-processor errors - messages will retry then hit DLQ"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.tx_processor_function_name, Resource = var.tx_processor_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  ok_actions          = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "tx_processor_duration" {
  alarm_name          = "${var.name_prefix}-tx-processor-duration"
  alarm_description   = "tx-processor p95 duration approaching 120s timeout"
  namespace           = "AWS/Lambda"
  metric_name         = "Duration"
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 2
  threshold           = 100000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.tx_processor_function_name, Resource = var.tx_processor_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "tx_processor_throttles" {
  alarm_name          = "${var.name_prefix}-tx-processor-throttles"
  alarm_description   = "tx-processor invocations are being throttled (SQS may be accumulating)"
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.tx_processor_function_name, Resource = var.tx_processor_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "tx_processor_concurrent" {
  alarm_name          = "${var.name_prefix}-tx-processor-concurrent"
  alarm_description   = "tx-processor is running at five or more concurrent executions"
  namespace           = "AWS/Lambda"
  metric_name         = "ConcurrentExecutions"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 4
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  dimensions          = { FunctionName = var.tx_processor_function_name, Resource = var.tx_processor_alias_arn }
  alarm_actions       = [aws_sns_topic.alarms.arn]
  tags                = local.common_tags
}

###############################################################################
# SQS ALARMS (4 alarms)
###############################################################################

resource "aws_cloudwatch_metric_alarm" "sqs_queue_depth" {
  alarm_name          = "${var.name_prefix}-sqs-queue-depth"
  alarm_description   = "Processing queue depth > 1000 (tx-processor not keeping up)"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 2
  threshold           = 1000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { QueueName = var.sqs_queue_name }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "sqs_oldest_message" {
  alarm_name          = "${var.name_prefix}-sqs-message-age"
  alarm_description   = "Oldest message in queue > 10 minutes (processing stalled)"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 600
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { QueueName = var.sqs_queue_name }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "dlq_depth" {
  alarm_name          = "${var.name_prefix}-dlq-not-empty"
  alarm_description   = "DLQ has messages - transactions failed after 3 retries"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { QueueName = var.dlq_name }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "dlq_age" {
  alarm_name          = "${var.name_prefix}-dlq-message-age"
  alarm_description   = "DLQ message older than 1 hour (dlq-handler not processing)"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 3600
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { QueueName = var.dlq_name }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

###############################################################################
# RDS ALARMS (5 alarms)
###############################################################################

resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${var.name_prefix}-rds-cpu"
  alarm_description   = "Aurora CPU > 80% (scoring + writes overloading the writer)"
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { DBClusterIdentifier = var.rds_cluster_id }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "rds_connections" {
  alarm_name          = "${var.name_prefix}-rds-connections"
  alarm_description   = "Aurora connection count > 90 (RDS Proxy limit approaching)"
  namespace           = "AWS/RDS"
  metric_name         = "DatabaseConnections"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 90
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { DBClusterIdentifier = var.rds_cluster_id }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "rds_replica_lag" {
  alarm_name          = "${var.name_prefix}-rds-replica-lag"
  alarm_description   = "Aurora reader lag > 2s (read queries returning stale data)"
  namespace           = "AWS/RDS"
  metric_name         = "AuroraReplicaLag"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 2000
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { DBClusterIdentifier = var.rds_cluster_id }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "rds_memory" {
  alarm_name          = "${var.name_prefix}-rds-memory"
  alarm_description   = "Aurora freeable memory < 100MB (pgvector index pressure)"
  namespace           = "AWS/RDS"
  metric_name         = "FreeableMemory"
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 2
  threshold           = 104857600
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { DBClusterIdentifier = var.rds_cluster_id }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "rds_deadlocks" {
  alarm_name          = "${var.name_prefix}-rds-deadlocks"
  alarm_description   = "Aurora deadlocks detected (concurrent writes competing)"
  namespace           = "AWS/RDS"
  metric_name         = "Deadlocks"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { DBClusterIdentifier = var.rds_cluster_id }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

###############################################################################
# BEDROCK / GENAI OBSERVABILITY ALARMS (4 alarms)
#
# Bedrock publishes to AWS/Bedrock namespace when invocation logging is ON.
# Metrics available: InvocationLatency, InvocationClientErrors,
# InvocationServerErrors, InvocationThrottles, GuardrailIntervention
###############################################################################

resource "aws_cloudwatch_metric_alarm" "bedrock_client_errors" {
  alarm_name          = "${var.name_prefix}-bedrock-client-errors"
  alarm_description   = "Bedrock client errors (malformed requests from Lambda)"
  namespace           = "AWS/Bedrock"
  metric_name         = "InvocationClientErrors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { ModelId = "us.amazon.nova-pro-v1:0" }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "bedrock_server_errors" {
  alarm_name          = "${var.name_prefix}-bedrock-server-errors"
  alarm_description   = "Bedrock server errors (AWS-side failure, retry)"
  namespace           = "AWS/Bedrock"
  metric_name         = "InvocationServerErrors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 2
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { ModelId = "us.amazon.nova-pro-v1:0" }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "bedrock_throttles" {
  alarm_name          = "${var.name_prefix}-bedrock-throttles"
  alarm_description   = "Bedrock throttles - reduce concurrency or request quota increase"
  namespace           = "AWS/Bedrock"
  metric_name         = "InvocationThrottles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions    = { ModelId = "us.amazon.nova-pro-v1:0" }
  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "bedrock_guardrail" {
  alarm_name          = "${var.name_prefix}-bedrock-guardrail-blocks"
  alarm_description   = "Guardrail blocked AI response (PII or off-topic detected in transaction data)"
  namespace           = "AWS/Bedrock"
  metric_name         = "GuardrailIntervention"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alarms.arn]
  tags          = local.common_tags
}

###############################################################################
# GENAI OBSERVABILITY - Log Metric Filters on the Bedrock invocation log group
#
# These create CW metrics from the structured JSON Bedrock emits so we can
# graph token usage, latency, and cost on the dashboard.
###############################################################################

resource "aws_cloudwatch_log_metric_filter" "bedrock_input_tokens" {
  name           = "${var.name_prefix}-bedrock-input-tokens"
  log_group_name = var.bedrock_log_group
  pattern        = "{ $.inputTokenCount > 0 }"

  metric_transformation {
    name      = "BedrockInputTokens"
    namespace = "FraudLens/GenAI"
    value     = "$.inputTokenCount"
    unit      = "Count"
  }
}

resource "aws_cloudwatch_log_metric_filter" "bedrock_output_tokens" {
  name           = "${var.name_prefix}-bedrock-output-tokens"
  log_group_name = var.bedrock_log_group
  pattern        = "{ $.outputTokenCount > 0 }"

  metric_transformation {
    name      = "BedrockOutputTokens"
    namespace = "FraudLens/GenAI"
    value     = "$.outputTokenCount"
    unit      = "Count"
  }
}

resource "aws_cloudwatch_log_metric_filter" "bedrock_latency" {
  name           = "${var.name_prefix}-bedrock-latency"
  log_group_name = var.bedrock_log_group
  pattern        = "{ $.invocationLatency > 0 }"

  metric_transformation {
    name      = "BedrockLatencyMs"
    namespace = "FraudLens/GenAI"
    value     = "$.invocationLatency"
    unit      = "Milliseconds"
  }
}

###############################################################################
# CLOUDWATCH DASHBOARD
# Single pane: pipeline health + GenAI observability + RDS + SQS
###############################################################################

resource "aws_cloudwatch_dashboard" "fraudlens" {
  dashboard_name = "${var.name_prefix}-dashboard"

  dashboard_body = jsonencode({
    widgets = [

      # Row 1: Pipeline flow title
      {
        type = "text", x = 0, y = 0, width = 24, height = 1,
        properties = {
          markdown = "## FraudLens - ${var.environment} | S3 → SQS → tx-processor → Bedrock → RDS"
        }
      },

      # Row 2: SQS queue depth + DLQ depth
      {
        type = "metric", x = 0, y = 1, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "SQS Queue Depth"
          period      = 300, stat = "Maximum", view = "timeSeries"
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.sqs_queue_name],
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.dlq_name, { color = "#d62728", label = "DLQ" }]
          ]
        }
      },

      # Row 2: SQS oldest message age
      {
        type = "metric", x = 8, y = 1, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "SQS Age of Oldest Message (s)"
          period      = 300, stat = "Maximum", view = "timeSeries"
          metrics = [
            ["AWS/SQS", "ApproximateAgeOfOldestMessage", "QueueName", var.sqs_queue_name]
          ]
        }
      },

      # Row 2: tx-processor invocations + errors
      {
        type = "metric", x = 16, y = 1, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "tx-processor: Invocations vs Errors"
          period      = 300, stat = "Sum", view = "timeSeries"
          metrics = [
            ["AWS/Lambda", "Invocations", "FunctionName", var.tx_processor_function_name, "Resource", var.tx_processor_alias_arn],
            ["AWS/Lambda", "Errors", "FunctionName", var.tx_processor_function_name, "Resource", var.tx_processor_alias_arn, { color = "#d62728" }]
          ]
        }
      },

      # Row 3: GenAI - token counts
      {
        type = "metric", x = 0, y = 7, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "Bedrock Token Usage"
          period      = 300, stat = "Sum", view = "timeSeries"
          metrics = [
            ["FraudLens/GenAI", "BedrockInputTokens", { label = "Input tokens" }],
            ["FraudLens/GenAI", "BedrockOutputTokens", { label = "Output tokens", color = "#2ca02c" }]
          ]
        }
      },

      # Row 3: GenAI - latency
      {
        type = "metric", x = 8, y = 7, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "Bedrock Invocation Latency (ms)"
          period      = 300, stat = "Average", view = "timeSeries"
          metrics = [
            ["FraudLens/GenAI", "BedrockLatencyMs"]
          ]
        }
      },

      # Row 3: Bedrock throttles + guardrail interventions
      {
        type = "metric", x = 16, y = 7, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "Bedrock Throttles + Guardrail Blocks"
          period      = 300, stat = "Sum", view = "timeSeries"
          metrics = [
            ["AWS/Bedrock", "InvocationThrottles", "ModelId", "us.amazon.nova-pro-v1:0", { label = "Throttles" }],
            ["AWS/Bedrock", "GuardrailIntervention", { label = "Guardrail blocks", color = "#d62728" }]
          ]
        }
      },

      # Row 4: API latency (api-query p95)
      {
        type = "metric", x = 0, y = 13, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "api-query p95 Duration (ms)"
          period      = 300, stat = "p95", view = "timeSeries"
          metrics = [
            ["AWS/Lambda", "Duration", "FunctionName", var.api_query_function_name, "Resource", var.api_query_alias_arn]
          ]
        }
      },

      # Row 4: Lambda concurrent executions
      {
        type = "metric", x = 8, y = 13, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "Lambda Concurrent Executions"
          period      = 60, stat = "Maximum", view = "timeSeries"
          metrics = [
            ["AWS/Lambda", "ConcurrentExecutions", "FunctionName", var.tx_processor_function_name, { label = "tx-processor" }],
            ["AWS/Lambda", "ConcurrentExecutions", "FunctionName", var.api_query_function_name, { label = "api-query" }]
          ]
        }
      },

      # Row 4: RDS CPU + connections
      {
        type = "metric", x = 16, y = 13, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "RDS CPU % + Connections"
          period      = 300, stat = "Average", view = "timeSeries"
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBClusterIdentifier", var.rds_cluster_id, { label = "CPU %" }],
            ["AWS/RDS", "DatabaseConnections", "DBClusterIdentifier", var.rds_cluster_id, { yAxis = "right", label = "Connections" }]
          ]
        }
      },

      # Row 5: RDS replica lag + deadlocks
      {
        type = "metric", x = 0, y = 19, width = 8, height = 6,
        properties = {
          region      = var.region
          annotations = { horizontal = [] }
          title       = "RDS Replica Lag (ms)"
          period      = 60, stat = "Maximum", view = "timeSeries"
          metrics = [
            ["AWS/RDS", "AuroraReplicaLag", "DBClusterIdentifier", var.rds_cluster_id]
          ]
        }
      },

      # Row 5: Alarm state overview
      {
        type = "alarm", x = 8, y = 19, width = 16, height = 6,
        properties = {
          title = "All Alarms Overview"
          alarms = [
            aws_cloudwatch_metric_alarm.dlq_depth.arn,
            aws_cloudwatch_metric_alarm.tx_processor_errors.arn,
            aws_cloudwatch_metric_alarm.bedrock_throttles.arn,
            aws_cloudwatch_metric_alarm.rds_cpu.arn,
            aws_cloudwatch_metric_alarm.api_query_errors.arn,
          ]
        }
      }
    ]
  })
}
