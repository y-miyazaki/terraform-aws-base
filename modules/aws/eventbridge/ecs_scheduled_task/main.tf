#--------------------------------------------------------------
# Module: aws/eventbridge/ecs_scheduled_task
# Purpose: Schedule enable and disable of EventBridge rules that trigger ECS tasks using EventBridge Scheduler.
#          Discovery is based on Cluster Name and Task Definition Family.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# eventbridge_scheduler_helper module for schedule filtering
#--------------------------------------------------------------
module "scheduler_helper" {
  source = "../../_internal/eventbridge_scheduler_helper"

  is_enabled = var.is_enabled

  create_auto_schedules     = var.create_auto_schedules
  manual_schedules          = var.schedules
  primary_key               = "task_definition" # Filter by task definition family name
  schedule_expression_start = var.schedule_expression_start
  schedule_expression_stop  = var.schedule_expression_stop
  source_schedules          = local.auto_discovered_schedules
}

# include/exclude lists are not passed to the helper: they are applied per rule below,
# so that one rule's match does not affect the other rules of the same task definition.

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  # 1. Get raw schedules from helper (User inputs: Cluster/Task)
  raw_schedules = module.scheduler_helper.schedules

  # 2. Resolve Rule Names and Flatten
  #    Each user input might map to multiple rules (though usually one)
  resolved_schedules_flat = flatten([
    for k, v in local.raw_schedules : [
      for rule_name in split(",", lookup(local.discovered_rules_map, "${v.ecs_cluster}/${v.task_definition}", "")) : {
        key                       = k
        key_name                  = replace("${k}-${rule_name}", "/", "-")
        rule_name                 = rule_name
        schedule_expression_start = v.schedule_expression_start
        schedule_expression_stop  = v.schedule_expression_stop
        description               = try(v.description, null)
        ecs_cluster               = v.ecs_cluster
        task_definition           = v.task_definition
      }
      # Include/exclude patterns match the task definition family or the rule name (auto-discovery only)
      if rule_name != "" && (!var.create_auto_schedules || (
        (length(var.auto_schedules_include_list) == 0 || anytrue([for pattern in var.auto_schedules_include_list : strcontains(v.task_definition, pattern) || strcontains(rule_name, pattern)])) &&
        !anytrue([for pattern in var.auto_schedules_exclude_list : strcontains(v.task_definition, pattern) || strcontains(rule_name, pattern)])
      ))
    ]
  ])

  # 3. Create final map for for_each
  #    Key format: "tfvars_key-rule_name" to ensure uniqueness
  final_schedules = {
    for item in local.resolved_schedules_flat : "${item.key}-${item.rule_name}" => item
  }
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource for DISABLE (stop ECS task rule).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "stop" {
  for_each = {
    for k, v in local.final_schedules : k => v
    if var.is_enabled && v.schedule_expression_stop != null
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Disable EventBridge rule ${each.value.rule_name} (Task: ${each.value.task_definition})")
  name                = substr("${var.name_prefix}${each.value.key_name}-disable-rule-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_stop
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:eventbridge:disableRule"
    role_arn = var.role_arn

    input = jsonencode({
      Name = each.value.rule_name
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}

#--------------------------------------------------------------
# Provides an EventBridge Scheduler Schedule resource for ENABLE (start ECS task rule).
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "start" {
  for_each = {
    for k, v in local.final_schedules : k => v
    if var.is_enabled && v.schedule_expression_start != null
  }

  region              = local.region
  description         = coalesce(try(each.value.description, null), var.description, "Enable EventBridge rule ${each.value.rule_name} (Task: ${each.value.task_definition})")
  name                = substr("${var.name_prefix}${each.value.key_name}-enable-rule-sch", 0, 63)
  schedule_expression = each.value.schedule_expression_start
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:eventbridge:enableRule"
    role_arn = var.role_arn

    input = jsonencode({
      Name = each.value.rule_name
    })

    retry_policy {
      maximum_event_age_in_seconds = var.retry_max_age_seconds
      maximum_retry_attempts       = var.retry_max_attempts
    }
  }
}
