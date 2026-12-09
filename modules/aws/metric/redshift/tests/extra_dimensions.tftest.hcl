mock_provider "aws" {}
mock_provider "external" {}

variables {
  alarm_actions = ["arn:aws:sns:ap-northeast-1:111111111111:test"]
  dimensions    = [{ ClusterIdentifier = "c1" }, { ClusterIdentifier = "c2" }]
  name_prefix   = "test-"
  region        = "ap-northeast-1"
}

run "default_keeps_cluster_only_alarms_and_default_wlm_queue" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.cpu_utilization) == 2 && contains(keys(aws_cloudwatch_metric_alarm.cpu_utilization), "c1")
    error_message = "metrics without extra dimensions keep one alarm per cluster keyed by cluster identifier"
  }
  assert {
    condition     = aws_cloudwatch_metric_alarm.wlm_queue_length["c1"].dimensions == tomap({ ClusterIdentifier = "c1", QueueName = "Default queue" }) && aws_cloudwatch_metric_alarm.wlm_queue_length["c1"].alarm_name == "test-metric-redshift-c1-wlm-queue-length"
    error_message = "wlm_* default keeps QueueName Default queue and the unchanged alarm name"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.query_duration) == 0 && length(aws_cloudwatch_metric_alarm.queries_completed_per_second) == 0 && length(aws_cloudwatch_metric_alarm.query_runtime_breakdown) == 0
    error_message = "metrics that need extra dimensions create no alarm without an entry"
  }
}

run "extra_dimensions_expand_per_set" {
  command = plan

  variables {
    threshold_override = { c1 = { schema_quota = { enabled = true } } }
    extra_dimensions = {
      query_duration   = [{ latency = "short" }, { latency = "long" }]
      schema_quota     = [{ Database = "dev", Schema = "Public_1" }]
      wlm_queue_length = [{ QueueName = "Default queue" }, { QueueName = "etl" }]
    }
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.query_duration) == 4 && contains(keys(aws_cloudwatch_metric_alarm.query_duration), "c2-long")
    error_message = "one alarm per cluster x extra dimension set, keyed by cluster and dimension values"
  }
  assert {
    condition     = aws_cloudwatch_metric_alarm.query_duration["c1-short"].dimensions == tomap({ ClusterIdentifier = "c1", latency = "short" }) && aws_cloudwatch_metric_alarm.query_duration["c1-short"].alarm_name == "test-metric-redshift-c1-short-query-duration"
    error_message = "extra dimensions are merged into the cluster dimensions and suffix the alarm name"
  }
  assert {
    condition     = contains(keys(aws_cloudwatch_metric_alarm.schema_quota), "c1-dev-public-1") && aws_cloudwatch_metric_alarm.schema_quota["c1-dev-public-1"].dimensions == tomap({ ClusterIdentifier = "c1", Database = "dev", Schema = "Public_1" })
    error_message = "suffix orders values by dimension name and sanitizes them"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.wlm_queue_length) == 4 && contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c1-default-queue") && length(aws_cloudwatch_metric_alarm.wlm_queue_wait_time) == 2
    error_message = "an entry replaces the wlm default; other wlm metrics keep the default"
  }
}

run "empty_list_is_no_entry" {
  command = plan

  variables {
    extra_dimensions = { query_duration = [] }
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.query_duration) == 0
    error_message = "an empty list behaves like no entry"
  }
}

run "unknown_metric_key_is_rejected" {
  command = plan

  variables {
    extra_dimensions = { not_a_metric = [{ latency = "short" }] }
  }

  expect_failures = [var.extra_dimensions]
}

run "empty_dimension_set_is_rejected" {
  command = plan

  variables {
    extra_dimensions = { query_duration = [{}] }
  }

  expect_failures = [var.extra_dimensions]
}

run "colliding_dimension_sets_are_rejected" {
  command = plan

  variables {
    extra_dimensions = { query_duration = [{ latency = "a b" }, { latency = "a-b" }] }
  }

  expect_failures = [var.extra_dimensions]
}

# Discovery works with manually given dimensions (create_auto_dimensions = false)
run "discovered_dimensions_expand_per_cluster" {
  command = plan

  variables {
    create_auto_extra_dimensions = true
    threshold_override           = { c1 = { schema_quota = { enabled = true } } }
  }

  override_data {
    target = data.external.list_dimensions[0]
    values = {
      result = {
        result = jsonencode({
          query_duration = { c1 = [{ latency = "short" }] }
          schema_quota   = { c1 = [{ Database = "dev", Schema = "public" }, { Database = "dev", Schema = "mart" }] }
        })
      }
    }
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.query_duration) == 1 && contains(keys(aws_cloudwatch_metric_alarm.query_duration), "c1-short")
    error_message = "discovered sets create alarms only for the cluster they were discovered on"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.schema_quota) == 2 && contains(keys(aws_cloudwatch_metric_alarm.schema_quota), "c1-dev-mart") && aws_cloudwatch_metric_alarm.schema_quota["c1-dev-public"].dimensions == tomap({ ClusterIdentifier = "c1", Database = "dev", Schema = "public" })
    error_message = "every discovered set becomes one alarm"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.storage_used) == 0 && length(aws_cloudwatch_metric_alarm.query_runtime_breakdown) == 0
    error_message = "required metrics without discovered sets create no alarm"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.cpu_utilization) == 2 && contains(keys(aws_cloudwatch_metric_alarm.cpu_utilization), "c2")
    error_message = "metrics that need no extra dimensions are unaffected by discovery"
  }
  assert {
    condition     = contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c1") && contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c2") && aws_cloudwatch_metric_alarm.wlm_queue_length["c2"].dimensions == tomap({ ClusterIdentifier = "c2", QueueName = "Default queue" })
    error_message = "wlm_* falls back to the Default queue when nothing is discovered"
  }
}

run "explicit_entry_overrides_discovery" {
  command = plan

  variables {
    create_auto_extra_dimensions = true
    extra_dimensions             = { query_duration = [{ latency = "long" }] }
    threshold_override           = { c1 = { schema_quota = { enabled = true } } }
  }

  override_data {
    target = data.external.list_dimensions[0]
    values = {
      result = {
        result = jsonencode({
          query_duration = { c1 = [{ latency = "short" }] }
          schema_quota   = { c1 = [{ Database = "dev", Schema = "public" }] }
        })
      }
    }
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.query_duration) == 2 && contains(keys(aws_cloudwatch_metric_alarm.query_duration), "c1-long") && contains(keys(aws_cloudwatch_metric_alarm.query_duration), "c2-long")
    error_message = "an explicit entry replaces discovery for every cluster"
  }
  assert {
    condition     = contains(keys(aws_cloudwatch_metric_alarm.schema_quota), "c1-dev-public")
    error_message = "metrics without an explicit entry still use discovery"
  }
}

run "discovered_default_queue_keeps_legacy_key" {
  command = plan

  variables {
    create_auto_extra_dimensions = true
  }

  override_data {
    target = data.external.list_dimensions[0]
    values = {
      result = {
        result = jsonencode({
          wlm_queue_length = { c1 = [{ QueueName = "Default queue" }], c2 = [{ QueueName = "Default queue" }, { QueueName = "etl" }] }
        })
      }
    }
  }

  assert {
    condition     = contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c1") && aws_cloudwatch_metric_alarm.wlm_queue_length["c1"].alarm_name == "test-metric-redshift-c1-wlm-queue-length"
    error_message = "a discovered Default queue keeps the legacy alarm key and name"
  }
  assert {
    condition     = length(aws_cloudwatch_metric_alarm.wlm_queue_length) == 3 && contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c2") && contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c2-etl")
    error_message = "other discovered queues get a suffixed alarm next to the legacy Default queue alarm"
  }
}

run "explicit_default_queue_entry_is_suffixed" {
  command = plan

  variables {
    extra_dimensions = { wlm_queue_length = [{ QueueName = "Default queue" }] }
  }

  assert {
    condition     = contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c1-default-queue")
    error_message = "an explicit entry is always suffixed, even for the Default queue"
  }
}

run "auto_dimensions_without_auto_extra_dimensions_does_no_discovery" {
  command = plan

  variables {
    create_auto_dimensions = true
  }

  override_data {
    target = data.external.list[0]
    values = {
      result = { list = "c1,c2" }
    }
  }

  assert {
    condition     = length(data.external.list_dimensions) == 0 && length(aws_cloudwatch_metric_alarm.query_duration) == 0
    error_message = "create_auto_dimensions alone does not discover extra dimensions"
  }
  assert {
    condition     = contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c1") && contains(keys(aws_cloudwatch_metric_alarm.wlm_queue_length), "c2")
    error_message = "wlm_* keeps the Default queue alarm per auto-discovered cluster"
  }
}

run "discovery_with_auto_dimensions_filters_to_discovered_clusters" {
  command = plan

  variables {
    create_auto_dimensions       = true
    create_auto_extra_dimensions = true
  }

  override_data {
    target = data.external.list[0]
    values = {
      result = { list = "c1" }
    }
  }

  override_data {
    target = data.external.list_dimensions[0]
    values = {
      result = {
        result = jsonencode({
          query_duration = { c1 = [{ latency = "short" }], other = [{ latency = "short" }] }
        })
      }
    }
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.query_duration) == 1 && contains(keys(aws_cloudwatch_metric_alarm.query_duration), "c1-short")
    error_message = "discovered sets of clusters outside the module cluster list are ignored"
  }
}
