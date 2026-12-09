#--------------------------------------------------------------
# Module: aws/eventbridge/batch
# Purpose: Schedule enable and disable of AWS Batch job queues using EventBridge Scheduler with auto-discovery support.
# Notes: Creates separate schedules for enable/disable if expressions provided; supports auto-discovery of Batch job queues.
#--------------------------------------------------------------
#--------------------------------------------------------------
# eventbridge_scheduler_helper module for schedule filtering
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}
module "scheduler_helper" {
  source = "../../_internal/eventbridge_scheduler_helper"

  is_enabled = var.is_enabled

  auto_schedules_exclude_list = var.auto_schedules_exclude_list
  auto_schedules_include_list = var.auto_schedules_include_list
  create_auto_schedules       = var.create_auto_schedules
  manual_schedules            = var.schedules
  primary_key                 = "job_queue"
  schedule_expression_start   = var.schedule_expression_start
  schedule_expression_stop    = var.schedule_expression_stop
  source_schedules            = local.auto_discovered_schedules
}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  schedules = module.scheduler_helper.schedules
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource for DISABLE (stop Batch job queue).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "stop" {
  for_each = {
    for k, v in local.schedules : k => v
    if var.is_enabled && v.schedule_expression_stop != null
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Disable AWS Batch job queue ${each.value.job_queue}")
  name                = substr("${var.name_prefix}${each.value.key_name}-disable-jq-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_stop
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:batch:updateJobQueue"
    role_arn = var.role_arn

    input = jsonencode({
      JobQueue = each.value.job_queue
      State    = "DISABLED"
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource for ENABLE (start Batch job queue).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "start" {
  for_each = {
    for k, v in local.schedules : k => v
    if var.is_enabled && v.schedule_expression_start != null
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Enable AWS Batch job queue ${each.value.job_queue}")
  name                = substr("${var.name_prefix}${each.value.key_name}-enable-jq-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_start
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:batch:updateJobQueue"
    role_arn = var.role_arn

    input = jsonencode({
      JobQueue = each.value.job_queue
      State    = "ENABLED"
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}
