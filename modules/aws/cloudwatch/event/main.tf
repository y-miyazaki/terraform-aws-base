#--------------------------------------------------------------
# Module: aws/cloudwatch/event
# Purpose: Manage an EventBridge rule and single target (ECS/SQS/Kinesis/Lambda/etc) with unified tagging and optional schedule or pattern.
# Notes: Must specify either schedule_expression or event_pattern. Supports multiple optional nested target configurations (ECS, Batch, SQS, Kinesis, Run Command, etc.).
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides an EventBridge Rule resource.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

resource "aws_cloudwatch_event_rule" "this" {
  region      = local.region
  description = try(var.aws_cloudwatch_event_rule.description, null)
  # A rule and its target must be on the same event bus, so the single event_bus_name given in aws_cloudwatch_event_target is shared by both.
  event_bus_name      = try(var.aws_cloudwatch_event_target.event_bus_name, null)
  event_pattern       = try(var.aws_cloudwatch_event_rule.event_pattern, null)
  name                = try(var.aws_cloudwatch_event_rule.name, null)
  role_arn            = try(var.aws_cloudwatch_event_rule.role_arn, null)
  schedule_expression = try(var.aws_cloudwatch_event_rule.schedule_expression, null)
  state               = try(var.aws_cloudwatch_event_rule.state, "ENABLED")

  tags = merge(var.tags, { Name = try(var.aws_cloudwatch_event_rule.name, null) })
}

#--------------------------------------------------------------
# Provides an EventBridge Target resource.
#--------------------------------------------------------------
# NOTE: dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Delivery failures are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_cloudwatch_event_target" "this" {
  region         = local.region
  arn            = try(var.aws_cloudwatch_event_target.arn, null)
  event_bus_name = try(var.aws_cloudwatch_event_target.event_bus_name, null)
  input          = try(var.aws_cloudwatch_event_target.input, null)
  input_path     = try(var.aws_cloudwatch_event_target.input_path, null)
  # role_arn is used for ecs_target
  role_arn  = try(var.aws_cloudwatch_event_target.role_arn, null)
  rule      = aws_cloudwatch_event_rule.this.name
  target_id = try(var.aws_cloudwatch_event_target.target_id, null)

  retry_policy {
    maximum_event_age_in_seconds = var.retry_policy.maximum_event_age_in_seconds
    maximum_retry_attempts       = var.retry_policy.maximum_retry_attempts
  }

  dynamic "run_command_targets" {
    for_each = coalesce(try(var.aws_cloudwatch_event_target.run_command_targets, null), [])

    content {
      key    = try(run_command_targets.value.key, null)
      values = try(run_command_targets.value.values, null)
    }
  }
  dynamic "ecs_target" {
    for_each = coalesce(try(var.aws_cloudwatch_event_target.ecs_target, null), [])

    content {
      group       = try(ecs_target.value.group, null)
      launch_type = try(ecs_target.value.launch_type, null)
      dynamic "network_configuration" {
        for_each = coalesce(try(ecs_target.value.network_configuration, null), [])

        content {
          subnets          = try(network_configuration.value.subnets, null)
          security_groups  = try(network_configuration.value.security_groups, null)
          assign_public_ip = try(network_configuration.value.assign_public_ip, null)
        }
      }
      platform_version    = try(ecs_target.value.platform_version, null)
      task_count          = try(ecs_target.value.task_count, null)
      task_definition_arn = try(ecs_target.value.task_definition_arn, null)
    }
  }
  dynamic "batch_target" {
    for_each = coalesce(try(var.aws_cloudwatch_event_target.batch_target, null), [])

    content {
      job_definition = try(batch_target.value.job_definition, null)
      job_name       = try(batch_target.value.job_name, null)
      array_size     = try(batch_target.value.array_size, null)
      job_attempts   = try(batch_target.value.job_attempts, null)
    }
  }
  dynamic "kinesis_target" {
    for_each = coalesce(try(var.aws_cloudwatch_event_target.kinesis_target, null), [])

    content {
      partition_key_path = try(kinesis_target.value.partition_key_path, null)
    }
  }
  dynamic "sqs_target" {
    for_each = coalesce(try(var.aws_cloudwatch_event_target.sqs_target, null), [])

    content {
      message_group_id = try(sqs_target.value.message_group_id, null)
    }
  }
  dynamic "input_transformer" {
    for_each = coalesce(try(var.aws_cloudwatch_event_target.input_transformer, null), [])

    content {
      input_paths    = try(input_transformer.value.input_paths, null)
      input_template = try(input_transformer.value.input_template, null)
    }
  }

  depends_on = [
    aws_cloudwatch_event_rule.this
  ]
}
