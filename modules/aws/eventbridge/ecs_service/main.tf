#--------------------------------------------------------------
# Module: aws/eventbridge/ecs_service
# Purpose: Schedule start and stop of multiple ECS Services using EventBridge Scheduler with auto-discovery support.
# Notes: Creates separate schedules for start/stop if expressions provided; supports auto-discovery of ECS services.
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

  additional_filter_keys      = ["ecs_cluster"]
  auto_schedules_exclude_list = var.auto_schedules_exclude_list
  auto_schedules_include_list = var.auto_schedules_include_list
  create_auto_schedules       = var.create_auto_schedules
  manual_schedules            = var.schedules
  primary_key                 = "ecs_service"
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
# Provides an EventBridge Scheduler Schedule resource for STOP (DesiredCount only when AutoScaling disabled).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "stop" {
  for_each = {
    for k, v in local.schedules : k => v
    if var.is_enabled && v.schedule_expression_stop != null && coalesce(try(v.has_autoscaling, 0), 0) == 0
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Stop ECS service ${each.value.ecs_service}")
  name                = substr("${var.name_prefix}${each.value.key_name}-stop-es-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_stop
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ecs:updateService"
    role_arn = var.role_arn

    input = jsonencode({
      Cluster      = each.value.ecs_cluster
      Service      = each.value.ecs_service
      DesiredCount = 0
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource to set Application Auto Scaling to 0 for STOP (when AutoScaling enabled).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "stop_autoscaling" {
  for_each = {
    for k, v in local.schedules : k => v
    if var.is_enabled && v.schedule_expression_stop != null && coalesce(try(v.has_autoscaling, 0), 0) == 1
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Set autoscaling min/max capacity to 0 for ECS service ${each.value.ecs_service}")
  name                = substr("${var.name_prefix}${each.value.key_name}-stop-as-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_stop
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:applicationautoscaling:registerScalableTarget"
    role_arn = var.role_arn

    input = jsonencode({
      ServiceNamespace  = "ecs"
      ResourceId        = "service/${each.value.ecs_cluster}/${each.value.ecs_service}"
      ScalableDimension = "ecs:service:DesiredCount"
      MinCapacity       = 0
      MaxCapacity       = 0
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource for START (DesiredCount only when AutoScaling disabled).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "start" {
  for_each = {
    for k, v in local.schedules : k => v
    if var.is_enabled && v.schedule_expression_start != null && coalesce(try(v.has_autoscaling, 0), 0) == 0
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Start ECS service ${each.value.ecs_service}")
  name                = substr("${var.name_prefix}${each.value.key_name}-start-es-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_start
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ecs:updateService"
    role_arn = var.role_arn

    input = jsonencode({
      Cluster      = each.value.ecs_cluster
      Service      = each.value.ecs_service
      DesiredCount = coalesce(each.value.desired_count, var.desired_count)
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource to restore Application Auto Scaling min capacity for START.
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "start_autoscaling" {
  for_each = {
    for k, v in local.schedules : k => v
    if var.is_enabled && v.schedule_expression_start != null && coalesce(try(v.has_autoscaling, 0), 0) == 1
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Restore autoscaling min/max capacity for ECS service ${each.value.ecs_service}")
  name                = substr("${var.name_prefix}${each.value.key_name}-start-as-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_start
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:applicationautoscaling:registerScalableTarget"
    role_arn = var.role_arn

    input = jsonencode({
      ServiceNamespace  = "ecs"
      ResourceId        = "service/${each.value.ecs_cluster}/${each.value.ecs_service}"
      ScalableDimension = "ecs:service:DesiredCount"
      # MinCapacity: Use discovered value if > 0, otherwise use var.autoscaling_min_capacity, minimum 1
      MinCapacity = max(1, try(each.value.autoscaling_min_capacity, 0) > 0 ? each.value.autoscaling_min_capacity : var.autoscaling_min_capacity)
      # MaxCapacity: Use discovered value if > 0, otherwise use var.autoscaling_max_capacity, at least equal to MinCapacity
      MaxCapacity = max(
        max(1, try(each.value.autoscaling_min_capacity, 0) > 0 ? each.value.autoscaling_min_capacity : var.autoscaling_min_capacity),
        try(each.value.autoscaling_max_capacity, 0) > 0 ? each.value.autoscaling_max_capacity : var.autoscaling_max_capacity
      )
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}
