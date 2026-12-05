#--------------------------------------------------------------
# Module: aws/security/cloudtrail/cloudtrail
# Purpose: Provision CloudTrail with optional dedicated S3 bucket, CloudWatch log integration, CIS metric filters/alarms, and SNS notifications.
# Notes: Extensive CloudWatch coverage (CloudWatch.1-CloudWatch.14); future improvement: parameterize CloudWatch control enablement flags individually.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region        = coalesce(var.region, data.aws_region.current.region)
  is_s3_enabled = var.is_enabled && var.is_s3_enabled
  bucket_id     = local.is_s3_enabled ? module.s3.s3_bucket_id : var.aws_s3_bucket_existing.bucket_id
  #   bucket_arn    = local.is_s3_enabled ? module.s3.s3_bucket_arn : var.aws_s3_bucket_existing.bucket_arn

  # Trailing newline kept as-is so the patterns do not change.
  cloudwatch_2_pattern = "${module.filter_pattern.cloudwatch_2_pattern}\n"
  cloudwatch_4_pattern = "${module.filter_pattern.cloudwatch_4_pattern}\n"
}

#--------------------------------------------------------------
# CloudWatch.2 / CloudWatch.4 filter patterns (shared helper)
#--------------------------------------------------------------
module "filter_pattern" {
  source = "../../../_internal/cloudtrail_filter_pattern"

  cloudwatch_2_event_exclusions = var.cloudwatch_2_event_exclusions
  cloudwatch_4_event_exclusions = var.cloudwatch_4_event_exclusions
}

#--------------------------------------------------------------
# Provides an SNS topic resource
#--------------------------------------------------------------
resource "aws_sns_topic" "this" {
  count = var.is_enabled ? 1 : 0

  region                                   = local.region
  application_failure_feedback_role_arn    = try(var.aws_sns_topic.application_failure_feedback_role_arn, null)
  application_success_feedback_role_arn    = try(var.aws_sns_topic.application_success_feedback_role_arn, null)
  application_success_feedback_sample_rate = try(var.aws_sns_topic.application_success_feedback_sample_rate, null)
  delivery_policy                          = try(var.aws_sns_topic.delivery_policy, null)
  display_name                             = try(var.aws_sns_topic.display_name, null)
  http_failure_feedback_role_arn           = try(var.aws_sns_topic.http_failure_feedback_role_arn, null)
  http_success_feedback_role_arn           = try(var.aws_sns_topic.http_success_feedback_role_arn, null)
  http_success_feedback_sample_rate        = try(var.aws_sns_topic.http_success_feedback_sample_rate, null)
  kms_master_key_id                        = var.sns_kms_master_key_id
  lambda_failure_feedback_role_arn         = try(var.aws_sns_topic.lambda_failure_feedback_role_arn, null)
  lambda_success_feedback_role_arn         = try(var.aws_sns_topic.lambda_success_feedback_role_arn, null)
  lambda_success_feedback_sample_rate      = try(var.aws_sns_topic.lambda_success_feedback_sample_rate, null)
  name                                     = try(var.aws_sns_topic.name, null)
  name_prefix                              = try(var.aws_sns_topic.name_prefix, null)
  policy                                   = try(var.aws_sns_topic.policy, null)
  sqs_failure_feedback_role_arn            = try(var.aws_sns_topic.sqs_failure_feedback_role_arn, null)
  sqs_success_feedback_role_arn            = try(var.aws_sns_topic.sqs_success_feedback_role_arn, null)
  sqs_success_feedback_sample_rate         = try(var.aws_sns_topic.sqs_success_feedback_sample_rate, null)

  tags = merge(var.tags, { Name = try(coalesce(var.aws_sns_topic.name, var.aws_sns_topic.name_prefix), null) })
}

#--------------------------------------------------------------
# Provides a resource for subscribing to SNS topics.
# Requires that an SNS topic exist for the subscription to attach to.
# This resource allows you to automatically place messages sent to SNS topics in SQS queues, send them as HTTP(S) POST requests to a given endpoint, send SMS messages, or notify devices / applications. The most likely use case for Terraform users will probably be SQS queues.
#--------------------------------------------------------------
resource "aws_sns_topic_subscription" "this" {
  count = var.is_enabled ? 1 : 0

  region                          = local.region
  confirmation_timeout_in_minutes = try(var.aws_sns_topic_subscription.confirmation_timeout_in_minutes, null)
  delivery_policy                 = try(var.aws_sns_topic_subscription.delivery_policy, null)
  endpoint                        = try(var.aws_sns_topic_subscription.endpoint, null)
  endpoint_auto_confirms          = try(var.aws_sns_topic_subscription.endpoint_auto_confirms, null)
  filter_policy                   = try(var.aws_sns_topic_subscription.filter_policy, null)
  protocol                        = try(var.aws_sns_topic_subscription.protocol, null)
  raw_message_delivery            = try(var.aws_sns_topic_subscription.raw_message_delivery, null)
  redrive_policy                  = try(var.aws_sns_topic_subscription.redrive_policy, null)
  topic_arn                       = aws_sns_topic.this[0].arn
}

#--------------------------------------------------------------
# Provides a CloudWatch Log Group resource.
#--------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  count = var.is_enabled ? 1 : 0

  region            = local.region
  kms_key_id        = try(var.aws_cloudwatch_log_group.kms_key_id, null)
  name              = var.aws_cloudwatch_log_group.name
  retention_in_days = var.aws_cloudwatch_log_group.retention_in_days

  tags = merge(var.tags, { Name = var.aws_cloudwatch_log_group.name })
}

#--------------------------------------------------------------
# (CloudWatch.1) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-1-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_1" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-1-root"
  pattern        = <<PATTERN
{$.userIdentity.type="Root" && $.userIdentity.invokedBy NOT EXISTS && $.eventType !="AwsServiceEvent"}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-1-root"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.1) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-1-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_1" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.1] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for root login attempts."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-1-root"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_1[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_1[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-1-root" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.2) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-2-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_2" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-2-unauthorized-operation-api"
  pattern        = local.cloudwatch_2_pattern

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-2-unauthorized-operation-api"
    namespace = "CloudTrail"
    value     = "1"
  }

  lifecycle {
    precondition {
      condition     = length(local.cloudwatch_2_pattern) <= 1024
      error_message = "The CloudWatch.2 filter pattern exceeds the 1024-character CloudWatch Logs limit. Reduce cloudwatch_2_event_exclusions."
    }
  }
}

#--------------------------------------------------------------
# (CloudWatch.2) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-2-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_2" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.2] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for unauthorized API calls."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-2-unauthorized-operation-api"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_2[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_2[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-2-unauthorized-operation-api" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.3) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-3-remediation
#--------------------------------------------------------------
# NOTE: Intentionally disabled (count = 0). CloudWatch.3 (console sign-in without MFA) is not used
# because MFA is no longer part of this baseline. Do not enable without revisiting that decision.
# Intentional: do NOT delete this block. It records the decision to keep CloudWatch.3 disabled (INT-03: reviews must not report it as dead code).
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_3" {
  count = 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-3-mfa"
  pattern        = <<PATTERN
{($.eventName="ConsoleLogin") && ($.additionalEventData.MFAUsed!="Yes") && ($.userIdentity.type="IAMUser") && ($.responseElements.ConsoleLogin="Success")}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-3-mfa"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.3) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-3-remediation
#--------------------------------------------------------------
# NOTE: Intentionally disabled (count = 0). CloudWatch.3 (console sign-in without MFA) is not used
# because MFA is no longer part of this baseline. Do not enable without revisiting that decision.
# Intentional: do NOT delete this block. It records the decision to keep CloudWatch.3 disabled (INT-03: reviews must not report it as dead code).
resource "aws_cloudwatch_metric_alarm" "cloudwatch_3" {
  count = 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.3] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for console logins that are not protected by multi-factor authentication (MFA)."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-3-mfa"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_3[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_3[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-3-mfa" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.4) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-4-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_4" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-4-iam-policy"
  pattern        = local.cloudwatch_4_pattern

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-4-iam-policy"
    namespace = "CloudTrail"
    value     = "1"
  }

  lifecycle {
    precondition {
      condition     = length(local.cloudwatch_4_pattern) <= 1024
      error_message = "The CloudWatch.4 filter pattern exceeds the 1024-character CloudWatch Logs limit. Reduce cloudwatch_4_event_exclusions."
    }
  }
}

#--------------------------------------------------------------
# (CloudWatch.4) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-4-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_4" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.4] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established changes made to Identity and Access Management (IAM) policies."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-4-iam-policy"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_4[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_4[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-4-iam-policy" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.5) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-5-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_5" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-5-cloudtrail"
  pattern        = <<PATTERN
{($.eventName=CreateTrail) || ($.eventName=UpdateTrail) || ($.eventName=DeleteTrail) || ($.eventName=StartLogging) || ($.eventName=StopLogging)}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-5-cloudtrail"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.5) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-5-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_5" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.5] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for detecting changes to CloudTrail's configurations."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-5-cloudtrail"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_5[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_5[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-5-cloudtrail" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.6) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-6-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_6" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-6-failed-authentication"
  pattern        = <<PATTERN
{($.eventName=ConsoleLogin) && ($.errorMessage="Failed authentication")}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-6-failed-authentication"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.6) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-6-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_6" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.6] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for failed console authentication attempts."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-6-failed-authentication"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_6[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_6[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-6-failed-authentication" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.7) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-7-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_7" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-7-cmk"
  pattern        = <<PATTERN
{($.eventSource=kms.amazonaws.com) && (($.eventName=DisableKey) || ($.eventName=ScheduleKeyDeletion))}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-7-cmk"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.7) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-7-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_7" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.7] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for customer created CMKs which have changed state to disabled or scheduled deletion."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-7-cmk"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_7[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_7[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-7-cmk" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.8) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-8-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_8" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-8-s3-bucket-policy"
  pattern        = <<PATTERN
{($.eventSource=s3.amazonaws.com) && (($.eventName=PutBucketAcl) || ($.eventName=PutBucketPolicy) || ($.eventName=PutBucketCors) || ($.eventName=PutBucketLifecycle) || ($.eventName=PutBucketReplication) || ($.eventName=DeleteBucketPolicy) || ($.eventName=DeleteBucketCors) || ($.eventName=DeleteBucketLifecycle) || ($.eventName=DeleteBucketReplication))}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-8-s3-bucket-policy"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.8) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-8-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_8" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.8] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for changes to S3 bucket policies."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-8-s3-bucket-policy"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_8[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_8[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-8-s3-bucket-policy" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.9) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-9-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_9" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-9-config"
  pattern        = <<PATTERN
{($.eventSource=config.amazonaws.com) && (($.eventName=StopConfigurationRecorder) || ($.eventName=DeleteDeliveryChannel) || ($.eventName=PutDeliveryChannel) || ($.eventName=PutConfigurationRecorder))}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-9-config"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.9) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-9-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_9" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.9] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for detecting changes to CloudTrail's configurations"
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-9-config"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_9[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_9[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-9-config" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.10) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-10-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_10" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-10-security-group"
  pattern        = <<PATTERN
{($.eventName=AuthorizeSecurityGroupIngress) || ($.eventName=AuthorizeSecurityGroupEgress) || ($.eventName=RevokeSecurityGroupIngress) || ($.eventName=RevokeSecurityGroupEgress) || ($.eventName=CreateSecurityGroup) || ($.eventName=DeleteSecurityGroup)}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-10-security-group"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.10) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-10-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_10" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.10] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. Security Groups are a stateful packet filter that controls ingress and egress traffic within a VPC. It is recommended that a metric filter and alarm be established changes to Security Groups."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-10-security-group"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_10[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_10[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-10-security-group" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.11) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-11-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_11" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-11-nacl"
  pattern        = <<PATTERN
{($.eventName=CreateNetworkAcl) || ($.eventName=CreateNetworkAclEntry) || ($.eventName=DeleteNetworkAcl) || ($.eventName=DeleteNetworkAclEntry) || ($.eventName=ReplaceNetworkAclEntry) || ($.eventName=ReplaceNetworkAclAssociation)}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-11-nacl"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.11) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-11-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_11" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.11] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. NACLs are used as a stateless packet filter to control ingress and egress traffic for subnets within a VPC. It is recommended that a metric filter and alarm be established for changes made to NACLs."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-11-nacl"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_11[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_11[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-11-nacl" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.12) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-12-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_12" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-12-network-gateways"
  pattern        = <<PATTERN
{($.eventName=CreateCustomerGateway) || ($.eventName=DeleteCustomerGateway) || ($.eventName=AttachInternetGateway) || ($.eventName=CreateInternetGateway) || ($.eventName=DeleteInternetGateway) || ($.eventName=DetachInternetGateway)}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-12-network-gateways"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.12) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-12-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_12" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.12] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. Network gateways are required to send/receive traffic to a destination outside of a VPC. It is recommended that a metric filter and alarm be established for changes to network gateways."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-12-network-gateways"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_12[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_12[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-12-network-gateways" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.13) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-13-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_13" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-13-route-table"
  pattern        = <<PATTERN
{($.eventName=CreateRoute) || ($.eventName=CreateRouteTable) || ($.eventName=ReplaceRoute) || ($.eventName=ReplaceRouteTableAssociation) || ($.eventName=DeleteRouteTable) || ($.eventName=DeleteRoute) || ($.eventName=DisassociateRouteTable)}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-13-route-table"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.13) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-13-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_13" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.13] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. Routing tables are used to route network traffic between subnets and to network gateways. It is recommended that a metric filter and alarm be established for changes to route tables."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-13-route-table"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_13[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_13[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-13-route-table" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# (CloudWatch.14) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-14-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_14" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name           = "${var.cloudwatch_name_prefix}cloudwatch-14-vpc"
  pattern        = <<PATTERN
{($.eventName=CreateVpc) || ($.eventName=DeleteVpc) || ($.eventName=ModifyVpcAttribute) || ($.eventName=AcceptVpcPeeringConnection) || ($.eventName=CreateVpcPeeringConnection) || ($.eventName=DeleteVpcPeeringConnection) || ($.eventName=RejectVpcPeeringConnection) || ($.eventName=AttachClassicLinkVpc) || ($.eventName=DetachClassicLinkVpc) || ($.eventName=DisableVpcClassicLink) || ($.eventName=EnableVpcClassicLink)}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}cloudwatch-14-vpc"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# (CloudWatch.14) Provides a CloudWatch Metric Alarm resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-14-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "cloudwatch_14" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[CloudWatch.14] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is possible to have more than 1 VPC within an account, in addition it is also possible to create a peer connection between 2 VPCs enabling network traffic to route between VPCs. It is recommended that a metric filter and alarm be established for changes made to VPCs."
  alarm_name                = "${var.cloudwatch_name_prefix}cloudwatch-14-vpc"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_14[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_14[0].metric_transformation[0].namespace
  ok_actions                = [aws_sns_topic.this[0].arn]
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}cloudwatch-14-vpc" })
  threshold                 = 1
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "this" {
  count = var.is_enabled ? 1 : 0

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  description           = try(var.aws_iam_role.description, null)
  force_detach_policies = true
  name                  = var.aws_iam_role.name
  path                  = try(var.aws_iam_role.path, "/")

  tags = merge(var.tags, { Name = var.aws_iam_role.name })
}

#--------------------------------------------------------------
# Provides an IAM policy.
#--------------------------------------------------------------
#tfsec:ignore:aws-iam-no-policy-wildcards
resource "aws_iam_policy" "this" {
  count = var.is_enabled ? 1 : 0

  description = try(var.aws_iam_policy.description, null)
  name        = var.aws_iam_policy.name
  path        = try(var.aws_iam_policy.path, "/")
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AWSCloudTrailCreateLogStream"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
        ]
        Resource = [
          "arn:aws:logs:${local.region}:${var.account_id}:log-group:${aws_cloudwatch_log_group.this[0].name}:log-stream:*"
        ]
      },
      {
        Sid    = "AWSCloudTrailPutLogEvents"
        Effect = "Allow"
        Action = [
          "logs:PutLogEvents",
        ]
        Resource = [
          "arn:aws:logs:${local.region}:${var.account_id}:log-group:${aws_cloudwatch_log_group.this[0].name}:log-stream:*"
        ]
      }
    ]
  })

  tags = merge(var.tags, { Name = var.aws_iam_policy.name })
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM role
#--------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "this" {
  count = var.is_enabled ? 1 : 0

  policy_arn = aws_iam_policy.this[0].arn
  role       = aws_iam_role.this[0].name
}

#--------------------------------------------------------------
# S3
# https://registry.terraform.io/modules/terraform-aws-modules/s3-bucket/aws/latest
#--------------------------------------------------------------
module "s3" {
  source = "terraform-aws-modules/s3-bucket/aws"
  # terraform-aws-modules/s3-bucket/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket/releases
  version = "5.18.0"

  region = local.region

  attach_access_log_delivery_policy         = true
  attach_analytics_destination_policy       = false
  attach_cloudtrail_log_delivery_policy     = true
  attach_deny_incorrect_encryption_headers  = false
  attach_deny_incorrect_kms_key_sse         = false
  attach_deny_insecure_transport_policy     = true
  attach_deny_ssec_encrypted_object_uploads = false
  attach_deny_unencrypted_object_uploads    = false
  attach_elb_log_delivery_policy            = false
  attach_inventory_destination_policy       = false
  attach_lb_log_delivery_policy             = false
  attach_policy                             = false
  attach_public_policy                      = true
  attach_require_latest_tls_policy          = true
  attach_waf_log_delivery_policy            = false
  block_public_acls                         = true
  block_public_policy                       = true
  bucket                                    = var.s3_bucket.bucket
  control_object_ownership                  = true
  create_bucket                             = local.is_s3_enabled
  force_destroy                             = false
  ignore_public_acls                        = true
  lifecycle_rule                            = var.s3_bucket.lifecycle_rule
  logging                                   = var.s3_bucket.logging
  object_ownership                          = var.s3_object_ownership
  restrict_public_buckets                   = true
  server_side_encryption_configuration      = var.s3_bucket.server_side_encryption_configuration
  tags                                      = var.tags
  versioning                                = var.s3_bucket.versioning
  website                                   = {}
}

#--------------------------------------------------------------
# Provides a CloudTrail resource.
#--------------------------------------------------------------
resource "aws_cloudtrail" "this" {
  count = var.is_enabled ? 1 : 0

  region                        = local.region
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.this[0].arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.this[0].arn
  enable_log_file_validation    = try(var.aws_cloudtrail.enable_log_file_validation, true)
  enable_logging                = try(var.aws_cloudtrail.enable_logging, true)
  include_global_service_events = try(var.aws_cloudtrail.include_global_service_events, true)
  is_multi_region_trail         = try(var.aws_cloudtrail.is_multi_region_trail, false)
  is_organization_trail         = try(var.aws_cloudtrail.is_organization_trail, false)
  kms_key_id                    = var.cloudtrail_kms_master_key_id
  name                          = var.aws_cloudtrail.name
  s3_bucket_name                = local.bucket_id
  s3_key_prefix                 = try(var.aws_cloudtrail.s3_key_prefix, null)
  sns_topic_name                = try(var.aws_cloudtrail.sns_topic_name, null)
  tags                          = merge(var.tags, { Name = var.aws_cloudtrail.name })

  dynamic "event_selector" {
    for_each = try(var.aws_cloudtrail.event_selector, [])

    content {
      read_write_type           = try(event_selector.value.read_write_type, null)
      include_management_events = try(event_selector.value.include_management_events, null)
      dynamic "data_resource" {
        for_each = try(event_selector.value.data_resource, [])

        content {
          type   = data_resource.value.type
          values = data_resource.value.values
        }
      }
    }
  }
  dynamic "insight_selector" {
    for_each = try(var.aws_cloudtrail.insight_selector, [])

    content {
      insight_type = try(insight_selector.value.insight_type, null)
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.this,
    aws_iam_role_policy_attachment.this,
    module.s3,
  ]
}

#--------------------------------------------------------------
# Metric filter and alarm for security service tampering.
# CloudWatch.1-14 do not cover disabling GuardDuty, Security Hub, Macie, Inspector or Access Analyzer.
# Fires on a single matching call, including denied attempts. No ok_actions: there is nothing to recover from.
#--------------------------------------------------------------
module "security_service_disable" {
  source = "../../../_internal/security_service_disable_alarm"

  is_enabled = var.is_enabled
  region     = local.region

  alarm_actions  = aws_sns_topic.this[*].arn
  log_group_name = one(aws_cloudwatch_log_group.this[*].name)
  name_prefix    = var.cloudwatch_name_prefix
  tags           = var.tags
}
