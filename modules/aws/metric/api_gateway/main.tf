#--------------------------------------------------------------
# Module: aws/metric/api_gateway
# Purpose: Provide CloudWatch metric alarms for API Gateway (errors, latency) with optional auto-discovery of APIs.
# Notes: Unified tagging applied; thresholds and dimensions configurable; auto discovery excludes patterns via exclude list.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Auto-discovery metric filter module
#--------------------------------------------------------------
module "helper" {
  source = "../../_internal/metric_helper"

  is_enabled = var.is_enabled

  base_threshold     = var.threshold
  create_auto        = var.create_auto_dimensions
  dimension_key      = "ApiName"
  exclude_list       = var.auto_dimensions_exclude_list
  include_list       = var.auto_dimensions_include_list
  manual_dimensions  = var.dimensions
  source_list        = var.create_auto_dimensions && length(data.external.list) > 0 ? [for v in split(",", data.external.list[0].result.list) : split(":", v)[length(split(":", v)) - 1]] : []
  threshold_override = var.threshold_override
}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  url = "https://docs.aws.amazon.com/apigateway/latest/developerguide/api-gateway-metrics-and-dimensions.html"

  # Use filtered results from helper module
  list                 = module.helper.list
  effective_thresholds = module.helper.effective_thresholds
}

#--------------------------------------------------------------
# For 4XXError
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "error_4xx" {
  for_each = {
    for k, v in local.list : k => v
    if var.is_enabled && local.effective_thresholds[k].error_4xx.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|API Gateway 4XX errors>(>= ${local.effective_thresholds[each.key].error_4xx.value}%)."
  alarm_name                = "${var.name_prefix}metric-api-gateway-${each.value.name}-4xx-error"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.key].error_4xx.datapoints_to_alarm
  evaluation_periods        = local.effective_thresholds[each.key].error_4xx.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  ok_actions                = var.ok_actions
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-api-gateway-${each.value.name}-4xx-error" })
  threshold                 = local.effective_thresholds[each.key].error_4xx.value
  treat_missing_data        = "notBreaching"

  metric_query {
    id          = "e1"
    expression  = "m1 / m2 * 100"
    label       = "4XXError"
    return_data = true
  }
  metric_query {
    id          = "m1"
    return_data = false
    metric {
      dimensions  = each.value.dimensions
      metric_name = "4XXError"
      namespace   = "AWS/ApiGateway"
      period      = var.period
      stat        = "Sum"
      unit        = "Count"
    }
  }
  metric_query {
    id          = "m2"
    return_data = false
    metric {
      dimensions  = each.value.dimensions
      metric_name = "Count"
      namespace   = "AWS/ApiGateway"
      period      = var.period
      stat        = "Sum"
      unit        = "Count"
    }
  }
}

#--------------------------------------------------------------
# For 5XXError
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "error_5xx" {
  for_each = {
    for k, v in local.list : k => v
    if var.is_enabled && local.effective_thresholds[k].error_5xx.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|API Gateway 5XX errors>(>= ${local.effective_thresholds[each.key].error_5xx.value}%)."
  alarm_name                = "${var.name_prefix}metric-api-gateway-${each.value.name}-5xx-error"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.key].error_5xx.datapoints_to_alarm
  evaluation_periods        = local.effective_thresholds[each.key].error_5xx.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  ok_actions                = var.ok_actions
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-api-gateway-${each.value.name}-5xx-error" })
  threshold                 = local.effective_thresholds[each.key].error_5xx.value
  treat_missing_data        = "notBreaching"

  metric_query {
    id          = "e1"
    expression  = "m1 / m2 * 100"
    label       = "5XXError"
    return_data = true
  }
  metric_query {
    id          = "m1"
    return_data = false
    metric {
      dimensions  = each.value.dimensions
      metric_name = "5XXError"
      namespace   = "AWS/ApiGateway"
      period      = var.period
      stat        = "Sum"
      unit        = "Count"
    }
  }
  metric_query {
    id          = "m2"
    return_data = false
    metric {
      dimensions  = each.value.dimensions
      metric_name = "Count"
      namespace   = "AWS/ApiGateway"
      period      = var.period
      stat        = "Sum"
      unit        = "Count"
    }
  }
}

#--------------------------------------------------------------
# For Latency
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "latency" {
  for_each = {
    for k, v in local.list : k => v
    if var.is_enabled && local.effective_thresholds[k].latency.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|API Gateway latency>(>= ${local.effective_thresholds[each.key].latency.value}ms)."
  alarm_name                = "${var.name_prefix}metric-api-gateway-${each.value.name}-latency"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.key].latency.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.key].latency.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "Latency"
  namespace                 = "AWS/ApiGateway"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Maximum"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-api-gateway-${each.value.name}-latency" })
  threshold                 = local.effective_thresholds[each.key].latency.value
  treat_missing_data        = "notBreaching"
  unit                      = "Milliseconds"
}

#--------------------------------------------------------------
# For IntegrationLatency
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "integration_latency" {
  for_each = {
    for k, v in local.list : k => v
    if var.is_enabled && local.effective_thresholds[k].integration_latency.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|API Gateway integration latency>(>= ${local.effective_thresholds[each.key].integration_latency.value}ms)."
  alarm_name                = "${var.name_prefix}metric-api-gateway-${each.value.name}-integration-latency"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.key].integration_latency.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.key].integration_latency.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "IntegrationLatency"
  namespace                 = "AWS/ApiGateway"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-api-gateway-${each.value.name}-integration-latency" })
  threshold                 = local.effective_thresholds[each.key].integration_latency.value
  treat_missing_data        = "notBreaching"
  unit                      = "Milliseconds"
}
