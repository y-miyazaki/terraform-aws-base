#--------------------------------------------------------------
# Module: aws/security/cloudtrail/controltower
# Purpose: Add CloudWatch metric filters/alarms and SNS notifications for existing ControlTower-managed CloudTrail.
# Notes: Assumes external CloudTrail and log group; future improvement: toggle individual CloudWatch controls via variables.
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides an SNS topic resource
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)

  # Trailing newline kept as-is so the patterns do not change.
  cloudwatch_2_pattern = module.filter_pattern.cloudwatch_2_pattern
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
# (CloudWatch.1) Provides a CloudWatch Log Metric Filter resource.
# https://docs.aws.amazon.com/securityhub/latest/userguide/cloudwatch-controls.html#cloudwatch-1-remediation
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "cloudwatch_1" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  alarm_description         = "[CloudWatch.4] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. It is recommended that a metric filter and alarm be established for changes made to Identity and Access Management (IAM) policies."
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  alarm_description         = "[CloudWatch.10] Real-time monitoring of API calls can be achieved by directing CloudTrail Logs to CloudWatch Logs and establishing corresponding metric filters and alarms. Security Groups are a stateful packet filter that controls ingress and egress traffic within a VPC. It is recommended that a metric filter and alarm be established for changes to Security Groups."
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
  log_group_name = var.cloudtrail_log_group_name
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
# Provides a CloudWatch Log Metric Filter resource (console sign-in failures).
# CloudWatch.3 only covers sign-ins without MFA, so failed sign-ins (password guessing) are detected here.
# https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-event-reference-aws-console-sign-in-events.html
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "console_login_failure" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = var.cloudtrail_log_group_name
  name           = "${var.cloudwatch_name_prefix}console-login-failure-burst"
  pattern        = <<PATTERN
{($.eventName="ConsoleLogin") && ($.responseElements.ConsoleLogin="Failure")}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}console-login-failure-burst"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# Provides a CloudWatch Metric Alarm resource (console sign-in failures).
# Fires when console_login_failure_threshold or more failed sign-ins occur within 5 minutes.
# No ok_actions: a recovery notice after every burst only adds noise.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "console_login_failure" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[Security] ${var.console_login_failure_threshold} or more failed AWS Management Console sign-ins within 5 minutes (possible password guessing)."
  alarm_name                = "${var.cloudwatch_name_prefix}console-login-failure-burst"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.console_login_failure[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.console_login_failure[0].metric_transformation[0].namespace
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}console-login-failure-burst" })
  threshold                 = var.console_login_failure_threshold
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# Provides a CloudWatch Metric Alarm resource (mass unauthorized API calls).
# CloudWatch.2 alerts on a single event; this alerts on volume (possible credential abuse or resource enumeration).
# It counts the metric of the CloudWatch.2 filter, so cloudwatch_2_event_exclusions is the single definition of known noise.
# Fires when unauthorized_operation_burst_threshold or more events occur within 5 minutes.
# No ok_actions: a recovery notice after every burst only adds noise.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "unauthorized_operation_burst" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[Security] ${var.unauthorized_operation_burst_threshold} or more UnauthorizedOperation/AccessDenied API errors within 5 minutes (possible credential abuse or resource enumeration)."
  alarm_name                = "${var.cloudwatch_name_prefix}unauthorized-operation-api-burst"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.cloudwatch_2[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.cloudwatch_2[0].metric_transformation[0].namespace
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}unauthorized-operation-api-burst" })
  threshold                 = var.unauthorized_operation_burst_threshold
  treat_missing_data        = "notBreaching"
}

#--------------------------------------------------------------
# Provides a CloudWatch Log Metric Filter resource (IAM Identity Center sign-in failures).
# A failed sign-in is a CredentialVerification event whose serviceEventDetails is "Failure"; UserAuthentication only records successes.
# https://docs.aws.amazon.com/singlesignon/latest/userguide/understanding-sign-in-events.html
#--------------------------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "identity_center_login_failure" {
  count = var.is_enabled ? 1 : 0

  region         = local.region
  log_group_name = var.cloudtrail_log_group_name
  name           = "${var.cloudwatch_name_prefix}identity-center-login-failure-burst"
  pattern        = <<PATTERN
{($.eventSource="signin.amazonaws.com") && ($.eventName="CredentialVerification") && ($.serviceEventDetails.CredentialVerification="Failure")}
PATTERN

  metric_transformation {
    name      = "${var.cloudwatch_name_prefix}identity-center-login-failure-burst"
    namespace = "CloudTrail"
    value     = "1"
  }
}

#--------------------------------------------------------------
# Provides a CloudWatch Metric Alarm resource (IAM Identity Center sign-in failures).
# Fires when identity_center_login_failure_threshold or more failed credential verifications occur within 5 minutes.
# No ok_actions: a recovery notice after every burst only adds noise.
#--------------------------------------------------------------
resource "aws_cloudwatch_metric_alarm" "identity_center_login_failure" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  actions_enabled           = true
  alarm_actions             = [aws_sns_topic.this[0].arn]
  alarm_description         = "[Security] ${var.identity_center_login_failure_threshold} or more failed IAM Identity Center sign-in credential verifications within 5 minutes (possible password guessing)."
  alarm_name                = "${var.cloudwatch_name_prefix}identity-center-login-failure-burst"
  comparison_operator       = "GreaterThanOrEqualToThreshold"
  evaluation_periods        = 1
  insufficient_data_actions = []
  metric_name               = aws_cloudwatch_log_metric_filter.identity_center_login_failure[0].id
  namespace                 = aws_cloudwatch_log_metric_filter.identity_center_login_failure[0].metric_transformation[0].namespace
  period                    = 300
  statistic                 = "Sum"
  tags                      = merge(var.tags, { Name = "${var.cloudwatch_name_prefix}identity-center-login-failure-burst" })
  threshold                 = var.identity_center_login_failure_threshold
  treat_missing_data        = "notBreaching"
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
  log_group_name = var.cloudtrail_log_group_name
  name_prefix    = var.cloudwatch_name_prefix
  tags           = var.tags
}
