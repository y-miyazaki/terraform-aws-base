#--------------------------------------------------------------
# Module: aws/metric/redshift
# Purpose: Provide CloudWatch metric alarms for Amazon Redshift clusters (performance, storage, query, WLM, and resource utilization).
# Notes: Includes auto-discovery of clusters and extra metric dimensions via external scripts when enabled; unified tagging pattern applied; future improvement: replace external data source with native data source when possible.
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
  dimension_key      = "ClusterIdentifier"
  exclude_list       = var.auto_dimensions_exclude_list
  include_list       = var.auto_dimensions_include_list
  manual_dimensions  = var.dimensions
  source_list        = var.create_auto_dimensions && length(data.external.list) > 0 ? split(",", data.external.list[0].result.list) : []
  threshold_override = var.threshold_override
}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  url = "https://docs.aws.amazon.com/redshift/latest/mgmt/metrics-listing.html"

  # Use filtered results from helper module
  list                 = module.helper.list
  effective_thresholds = module.helper.effective_thresholds
}

#--------------------------------------------------------------
# Locals - Alarm instances (cluster x extra dimension set)
# local.alarms[metric_key][instance_key] = { cluster, name, dimensions }
# Extra dimension sets per metric and cluster are chosen in this order:
#   1. var.extra_dimensions entry (applies to every cluster; one alarm per set)
#   2. Sets discovered by scripts/list_dimensions.sh when create_auto_extra_dimensions is true (per cluster of the cluster list)
#   3. WLM metrics: { QueueName = "Default queue" }
#   4. Metrics that never emit data without extra dimensions: no alarm
#   5. Other metrics: one alarm with the cluster dimensions only (key/name = cluster)
# The instance key and alarm name of a set are "<cluster>-<sanitized dimension values ordered by dimension name>".
# Exception: a { QueueName = "Default queue" } set of a wlm_* metric that is not set in var.extra_dimensions keeps
# the legacy instance key and alarm name (key/name = cluster) so that existing alarms are not recreated.
#--------------------------------------------------------------
locals {
  # Metrics that CloudWatch publishes only with dimensions beyond ClusterIdentifier
  extra_dimensions_required_metrics = [
    "percentage_quota_used",
    "queries_completed_per_second",
    "query_duration",
    "query_runtime_breakdown",
    "schema_quota",
    "storage_used",
  ]

  # Extra dimensions applied when nothing is set or discovered for the metric
  extra_dimensions_default = {
    wlm_queries_completed_per_second = { QueueName = "Default queue" }
    wlm_query_duration               = { QueueName = "Default queue" }
    wlm_queue_length                 = { QueueName = "Default queue" }
    wlm_queue_wait_time              = { QueueName = "Default queue" }
    wlm_running_queries              = { QueueName = "Default queue" }
  }

  extra_dimensions_user = { for m, sets in var.extra_dimensions : m => sets if length(sets) > 0 }

  # Discovered sets: metric key -> cluster identifier -> list of dimension maps
  extra_dimensions_discovered = jsondecode(length(data.external.list_dimensions) > 0 ? data.external.list_dimensions[0].result.result : "{}")

  alarm_set_metrics = distinct(concat(
    keys(var.threshold),
    keys(local.extra_dimensions_default),
    keys(local.extra_dimensions_user),
    local.extra_dimensions_required_metrics,
  ))

  # alarm_sets[metric_key][cluster] = list of { dimensions, suffix }
  alarm_sets = {
    for m in local.alarm_set_metrics : m => {
      for ck in keys(local.list) : ck => [
        for dims in(
          contains(keys(local.extra_dimensions_user), m) ? local.extra_dimensions_user[m]
          : length(try(local.extra_dimensions_discovered[m][ck], [])) > 0 ? local.extra_dimensions_discovered[m][ck]
          : contains(keys(local.extra_dimensions_default), m) ? [local.extra_dimensions_default[m]]
          : contains(local.extra_dimensions_required_metrics, m) ? []
          : [{}]
          ) : {
          dimensions = dims
          suffix = (
            length(dims) == 0
            || (
              !contains(keys(local.extra_dimensions_user), m)
              && contains(keys(local.extra_dimensions_default), m)
              && length(dims) == 1
              && try(dims["QueueName"], "") == local.extra_dimensions_default[m]["QueueName"]
            )
            ? "" : "-${join("-", [for k in sort(keys(dims)) : trim(lower(replace(dims[k], "/[^A-Za-z0-9]+/", "-")), "-")])}"
          )
        }
      ]
    }
  }

  alarms = {
    for m, by_cluster in local.alarm_sets : m => merge([
      for ck, cv in local.list : {
        for s in by_cluster[ck] : "${ck}${s.suffix}" => {
          cluster    = ck
          dimensions = merge(cv.dimensions, s.dimensions)
          name       = "${cv.name}${s.suffix}"
        }
      }
    ]...)
  }
}

#--------------------------------------------------------------
# For CommitQueueLength
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "commit_queue_length" {
  for_each = {
    for k, v in local.alarms["commit_queue_length"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].commit_queue_length.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift CommitQueueLength>(>= ${local.effective_thresholds[each.value.cluster].commit_queue_length.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-commit-queue-length"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].commit_queue_length.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].commit_queue_length.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "CommitQueueLength"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-commit-queue-length" })
  threshold                 = local.effective_thresholds[each.value.cluster].commit_queue_length.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For ConcurrencyScalingActiveClusters
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "concurrency_scaling_active_clusters" {
  for_each = {
    for k, v in local.alarms["concurrency_scaling_active_clusters"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].concurrency_scaling_active_clusters.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift ConcurrencyScalingActiveClusters>(>= ${local.effective_thresholds[each.value.cluster].concurrency_scaling_active_clusters.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-concurrency-scaling-active-clusters"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].concurrency_scaling_active_clusters.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].concurrency_scaling_active_clusters.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "ConcurrencyScalingActiveClusters"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-concurrency-scaling-active-clusters" })
  threshold                 = local.effective_thresholds[each.value.cluster].concurrency_scaling_active_clusters.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For ConcurrencyScalingSeconds
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "concurrency_scaling_seconds" {
  for_each = {
    for k, v in local.alarms["concurrency_scaling_seconds"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].concurrency_scaling_seconds.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift ConcurrencyScalingSeconds>(>= ${local.effective_thresholds[each.value.cluster].concurrency_scaling_seconds.value}s)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-concurrency-scaling-seconds"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].concurrency_scaling_seconds.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].concurrency_scaling_seconds.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "ConcurrencyScalingSeconds"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-concurrency-scaling-seconds" })
  threshold                 = local.effective_thresholds[each.value.cluster].concurrency_scaling_seconds.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For CPUUtilization
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cpu_utilization" {
  for_each = {
    for k, v in local.alarms["cpu_utilization"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].cpu_utilization.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift CPUUtilization>(>= ${local.effective_thresholds[each.value.cluster].cpu_utilization.value}%)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-cpu-utilization"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].cpu_utilization.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].cpu_utilization.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "CPUUtilization"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-cpu-utilization" })
  threshold                 = local.effective_thresholds[each.value.cluster].cpu_utilization.value
  treat_missing_data        = "notBreaching"
  unit                      = "Percent"
}

#--------------------------------------------------------------
# For DatabaseConnections
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "database_connections" {
  for_each = {
    for k, v in local.alarms["database_connections"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].database_connections.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift DatabaseConnections>(>= ${local.effective_thresholds[each.value.cluster].database_connections.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-database-connections"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].database_connections.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].database_connections.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "DatabaseConnections"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-database-connections" })
  threshold                 = local.effective_thresholds[each.value.cluster].database_connections.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For HealthStatus
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "health_status" {
  for_each = {
    for k, v in local.alarms["health_status"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].health_status.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift HealthStatus>(< ${local.effective_thresholds[each.value.cluster].health_status.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-health-status"
  comparison_operator       = "LessThanThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].health_status.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].health_status.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "HealthStatus"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Minimum"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-health-status" })
  threshold                 = local.effective_thresholds[each.value.cluster].health_status.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For MaintenanceMode
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "maintenance_mode" {
  for_each = {
    for k, v in local.alarms["maintenance_mode"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].maintenance_mode.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift MaintenanceMode>(>= ${local.effective_thresholds[each.value.cluster].maintenance_mode.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-maintenance-mode"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].maintenance_mode.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].maintenance_mode.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "MaintenanceMode"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Maximum"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-maintenance-mode" })
  threshold                 = local.effective_thresholds[each.value.cluster].maintenance_mode.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For MaxConfiguredConcurrencyScalingClusters
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "max_configured_concurrency_scaling_clusters" {
  for_each = {
    for k, v in local.alarms["max_configured_concurrency_scaling_clusters"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].max_configured_concurrency_scaling_clusters.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift MaxConfiguredConcurrencyScalingClusters>(>= ${local.effective_thresholds[each.value.cluster].max_configured_concurrency_scaling_clusters.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-max-configured-concurrency-scaling-clusters"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].max_configured_concurrency_scaling_clusters.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].max_configured_concurrency_scaling_clusters.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "MaxConfiguredConcurrencyScalingClusters"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-max-configured-concurrency-scaling-clusters" })
  threshold                 = local.effective_thresholds[each.value.cluster].max_configured_concurrency_scaling_clusters.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For NetworkReceiveThroughput
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "network_receive_throughput" {
  for_each = {
    for k, v in local.alarms["network_receive_throughput"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].network_receive_throughput.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift NetworkReceiveThroughput>(>= ${local.effective_thresholds[each.value.cluster].network_receive_throughput.value}Bytes/Second)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-network-receive-throughput"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].network_receive_throughput.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].network_receive_throughput.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "NetworkReceiveThroughput"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-network-receive-throughput" })
  threshold                 = local.effective_thresholds[each.value.cluster].network_receive_throughput.value
  treat_missing_data        = "notBreaching"
  unit                      = "Bytes/Second"
}

#--------------------------------------------------------------
# For NumExceededSchemaQuotas
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "num_exceeded_schema_quotas" {
  for_each = {
    for k, v in local.alarms["num_exceeded_schema_quotas"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].num_exceeded_schema_quotas.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift NumExceededSchemaQuotas>(> ${local.effective_thresholds[each.value.cluster].num_exceeded_schema_quotas.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-num-exceeded-schema-quotas"
  comparison_operator       = "GreaterThanThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].num_exceeded_schema_quotas.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].num_exceeded_schema_quotas.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "NumExceededSchemaQuotas"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Maximum"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-num-exceeded-schema-quotas" })
  threshold                 = local.effective_thresholds[each.value.cluster].num_exceeded_schema_quotas.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For NetworkTransmitThroughput
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "network_transmit_throughput" {
  for_each = {
    for k, v in local.alarms["network_transmit_throughput"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].network_transmit_throughput.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift NetworkTransmitThroughput>(>= ${local.effective_thresholds[each.value.cluster].network_transmit_throughput.value}Bytes/Second)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-network-transmit-throughput"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].network_transmit_throughput.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].network_transmit_throughput.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "NetworkTransmitThroughput"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-network-transmit-throughput" })
  threshold                 = local.effective_thresholds[each.value.cluster].network_transmit_throughput.value
  treat_missing_data        = "notBreaching"
  unit                      = "Bytes/Second"
}

#--------------------------------------------------------------
# For PercentageDiskSpaceUsed
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "percentage_disk_space_used" {
  for_each = {
    for k, v in local.alarms["percentage_disk_space_used"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].percentage_disk_space_used.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift PercentageDiskSpaceUsed>(>= ${local.effective_thresholds[each.value.cluster].percentage_disk_space_used.value}%)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-percentage-disk-space-used"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].percentage_disk_space_used.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].percentage_disk_space_used.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "PercentageDiskSpaceUsed"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-percentage-disk-space-used" })
  threshold                 = local.effective_thresholds[each.value.cluster].percentage_disk_space_used.value
  treat_missing_data        = "notBreaching"
  unit                      = "Percent"
}

#--------------------------------------------------------------
# For PercentageQuotaUsed
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "percentage_quota_used" {
  for_each = {
    for k, v in local.alarms["percentage_quota_used"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].percentage_quota_used.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift PercentageQuotaUsed>(>= ${local.effective_thresholds[each.value.cluster].percentage_quota_used.value}%)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-percentage-quota-used"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].percentage_quota_used.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].percentage_quota_used.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "PercentageQuotaUsed"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-percentage-quota-used" })
  threshold                 = local.effective_thresholds[each.value.cluster].percentage_quota_used.value
  treat_missing_data        = "notBreaching"
  unit                      = "Percent"
}

#--------------------------------------------------------------
# For QueriesCompletedPerSecond
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "queries_completed_per_second" {
  for_each = {
    for k, v in local.alarms["queries_completed_per_second"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].queries_completed_per_second.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift QueriesCompletedPerSecond>(>= ${local.effective_thresholds[each.value.cluster].queries_completed_per_second.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-queries-completed-per-second"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].queries_completed_per_second.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].queries_completed_per_second.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "QueriesCompletedPerSecond"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-queries-completed-per-second" })
  threshold                 = local.effective_thresholds[each.value.cluster].queries_completed_per_second.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count/Second"
}

#--------------------------------------------------------------
# For QueryDuration
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "query_duration" {
  for_each = {
    for k, v in local.alarms["query_duration"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].query_duration.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift QueryDuration>(>= ${local.effective_thresholds[each.value.cluster].query_duration.value}Microseconds)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-query-duration"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].query_duration.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].query_duration.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "QueryDuration"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-query-duration" })
  threshold                 = local.effective_thresholds[each.value.cluster].query_duration.value
  treat_missing_data        = "notBreaching"
  unit                      = "Microseconds"
}

#--------------------------------------------------------------
# For QueryRuntimeBreakdown
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "query_runtime_breakdown" {
  for_each = {
    for k, v in local.alarms["query_runtime_breakdown"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].query_runtime_breakdown.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift QueryRuntimeBreakdown>(>= ${local.effective_thresholds[each.value.cluster].query_runtime_breakdown.value}Milliseconds)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-query-runtime-breakdown"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].query_runtime_breakdown.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].query_runtime_breakdown.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "QueryRuntimeBreakdown"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-query-runtime-breakdown" })
  threshold                 = local.effective_thresholds[each.value.cluster].query_runtime_breakdown.value
  treat_missing_data        = "notBreaching"
  unit                      = "Milliseconds"
}

#--------------------------------------------------------------
# For ReadIOPS
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "read_iops" {
  for_each = {
    for k, v in local.alarms["read_iops"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].read_iops.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift ReadIOPS>(>= ${local.effective_thresholds[each.value.cluster].read_iops.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-read-iops"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].read_iops.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].read_iops.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "ReadIOPS"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-read-iops" })
  threshold                 = local.effective_thresholds[each.value.cluster].read_iops.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count/Second"
}

#--------------------------------------------------------------
# For ReadLatency
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "read_latency" {
  for_each = {
    for k, v in local.alarms["read_latency"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].read_latency.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift ReadLatency>(>= ${local.effective_thresholds[each.value.cluster].read_latency.value}s)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-read-latency"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].read_latency.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].read_latency.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "ReadLatency"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-read-latency" })
  threshold                 = local.effective_thresholds[each.value.cluster].read_latency.value
  treat_missing_data        = "notBreaching"
  unit                      = "Seconds"
}

#--------------------------------------------------------------
# For ReadThroughput
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "read_throughput" {
  for_each = {
    for k, v in local.alarms["read_throughput"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].read_throughput.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift ReadThroughput>(>= ${local.effective_thresholds[each.value.cluster].read_throughput.value}Bytes)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-read-throughput"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].read_throughput.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].read_throughput.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "ReadThroughput"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-read-throughput" })
  threshold                 = local.effective_thresholds[each.value.cluster].read_throughput.value
  treat_missing_data        = "notBreaching"
  unit                      = "Bytes"
}

#--------------------------------------------------------------
# For RedshiftManagedStorageTotalCapacity
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "redshift_managed_storage_total_capacity" {
  for_each = {
    for k, v in local.alarms["redshift_managed_storage_total_capacity"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].redshift_managed_storage_total_capacity.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift RedshiftManagedStorageTotalCapacity>(>= ${local.effective_thresholds[each.value.cluster].redshift_managed_storage_total_capacity.value}Megabytes)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-redshift-managed-storage-total-capacity"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].redshift_managed_storage_total_capacity.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].redshift_managed_storage_total_capacity.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "RedshiftManagedStorageTotalCapacity"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-redshift-managed-storage-total-capacity" })
  threshold                 = local.effective_thresholds[each.value.cluster].redshift_managed_storage_total_capacity.value
  treat_missing_data        = "notBreaching"
  unit                      = "Megabytes"
}

#--------------------------------------------------------------
# For SchemaQuota
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "schema_quota" {
  for_each = {
    for k, v in local.alarms["schema_quota"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].schema_quota.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift SchemaQuota>(>= ${local.effective_thresholds[each.value.cluster].schema_quota.value}Megabytes)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-schema-quota"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].schema_quota.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].schema_quota.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "SchemaQuota"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-schema-quota" })
  threshold                 = local.effective_thresholds[each.value.cluster].schema_quota.value
  treat_missing_data        = "notBreaching"
  unit                      = "Megabytes"
}

#--------------------------------------------------------------
# For StorageUsed
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "storage_used" {
  for_each = {
    for k, v in local.alarms["storage_used"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].storage_used.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift StorageUsed>(>= ${local.effective_thresholds[each.value.cluster].storage_used.value}Megabytes)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-storage-used"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].storage_used.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].storage_used.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "StorageUsed"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-storage-used" })
  threshold                 = local.effective_thresholds[each.value.cluster].storage_used.value
  treat_missing_data        = "notBreaching"
  unit                      = "Megabytes"
}

#--------------------------------------------------------------
# For TotalTableCount
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "total_table_count" {
  for_each = {
    for k, v in local.alarms["total_table_count"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].total_table_count.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift TotalTableCount>(>= ${local.effective_thresholds[each.value.cluster].total_table_count.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-total-table-count"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].total_table_count.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].total_table_count.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "TotalTableCount"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-total-table-count" })
  threshold                 = local.effective_thresholds[each.value.cluster].total_table_count.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For WLMQueueLength
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "wlm_queue_length" {
  for_each = {
    for k, v in local.alarms["wlm_queue_length"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].wlm_queue_length.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WLMQueueLength>(>= ${local.effective_thresholds[each.value.cluster].wlm_queue_length.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-queue-length"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].wlm_queue_length.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].wlm_queue_length.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WLMQueueLength"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-queue-length" })
  threshold                 = local.effective_thresholds[each.value.cluster].wlm_queue_length.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For WLMQueueWaitTime
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "wlm_queue_wait_time" {
  for_each = {
    for k, v in local.alarms["wlm_queue_wait_time"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].wlm_queue_wait_time.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WLMQueueWaitTime>(>= ${local.effective_thresholds[each.value.cluster].wlm_queue_wait_time.value}ms)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-queue-wait-time"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].wlm_queue_wait_time.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].wlm_queue_wait_time.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WLMQueueWaitTime"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-queue-wait-time" })
  threshold                 = local.effective_thresholds[each.value.cluster].wlm_queue_wait_time.value
  treat_missing_data        = "notBreaching"
  unit                      = "Milliseconds"
}

#--------------------------------------------------------------
# For WLMQueriesCompletedPerSecond
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "wlm_queries_completed_per_second" {
  for_each = {
    for k, v in local.alarms["wlm_queries_completed_per_second"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].wlm_queries_completed_per_second.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WLMQueriesCompletedPerSecond>(>= ${local.effective_thresholds[each.value.cluster].wlm_queries_completed_per_second.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-enabled-wlm-queries-completed-per-second"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].wlm_queries_completed_per_second.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].wlm_queries_completed_per_second.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WLMQueriesCompletedPerSecond"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-enabled-wlm-queries-completed-per-second" })
  threshold                 = local.effective_thresholds[each.value.cluster].wlm_queries_completed_per_second.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count/Second"
}

#--------------------------------------------------------------
# For WLMQueryDuration
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "wlm_query_duration" {
  for_each = {
    for k, v in local.alarms["wlm_query_duration"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].wlm_query_duration.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WLMQueryDuration>(>= ${local.effective_thresholds[each.value.cluster].wlm_query_duration.value}Microseconds)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-query-duration"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].wlm_query_duration.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].wlm_query_duration.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WLMQueryDuration"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-query-duration" })
  threshold                 = local.effective_thresholds[each.value.cluster].wlm_query_duration.value
  treat_missing_data        = "notBreaching"
  unit                      = "Microseconds"
}

#--------------------------------------------------------------
# For WLMRunningQueries
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "wlm_running_queries" {
  for_each = {
    for k, v in local.alarms["wlm_running_queries"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].wlm_running_queries.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WLMRunningQueries>(>= ${local.effective_thresholds[each.value.cluster].wlm_running_queries.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-running-queries"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].wlm_running_queries.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].wlm_running_queries.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WLMRunningQueries"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-wlm-running-queries" })
  threshold                 = local.effective_thresholds[each.value.cluster].wlm_running_queries.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count"
}

#--------------------------------------------------------------
# For WriteIOPS
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "write_iops" {
  for_each = {
    for k, v in local.alarms["write_iops"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].write_iops.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WriteIOPS>(>= ${local.effective_thresholds[each.value.cluster].write_iops.value})."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-write-iops"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].write_iops.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].write_iops.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WriteIOPS"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-write-iops" })
  threshold                 = local.effective_thresholds[each.value.cluster].write_iops.value
  treat_missing_data        = "notBreaching"
  unit                      = "Count/Second"
}

#--------------------------------------------------------------
# For WriteLatency
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "write_latency" {
  for_each = {
    for k, v in local.alarms["write_latency"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].write_latency.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WriteLatency>(>= ${local.effective_thresholds[each.value.cluster].write_latency.value}s)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-write-latency"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].write_latency.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].write_latency.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WriteLatency"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-write-latency" })
  threshold                 = local.effective_thresholds[each.value.cluster].write_latency.value
  treat_missing_data        = "notBreaching"
  unit                      = "Seconds"
}

#--------------------------------------------------------------
# For WriteThroughput
# Provides a CloudWatch Metric Alarm resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "write_throughput" {
  for_each = {
    for k, v in local.alarms["write_throughput"] : k => v
    if var.is_enabled && local.effective_thresholds[v.cluster].write_throughput.enabled
  }

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = var.alarm_actions
  alarm_description         = "This is an alarm to check for <${local.url}|Redshift WriteThroughput>(>= ${local.effective_thresholds[each.value.cluster].write_throughput.value}Bytes)."
  alarm_name                = "${var.name_prefix}metric-redshift-${each.value.name}-write-throughput"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm       = local.effective_thresholds[each.value.cluster].write_throughput.datapoints_to_alarm
  dimensions                = each.value.dimensions
  evaluation_periods        = local.effective_thresholds[each.value.cluster].write_throughput.evaluation_periods
  insufficient_data_actions = var.insufficient_data_actions
  metric_name               = "WriteThroughput"
  namespace                 = "AWS/Redshift"
  ok_actions                = var.ok_actions
  period                    = var.period
  statistic                 = "Average"
  tags                      = merge(var.tags, { Name = "${var.name_prefix}metric-redshift-${each.value.name}-write-throughput" })
  threshold                 = local.effective_thresholds[each.value.cluster].write_throughput.value
  treat_missing_data        = "notBreaching"
  unit                      = "Bytes"
}
