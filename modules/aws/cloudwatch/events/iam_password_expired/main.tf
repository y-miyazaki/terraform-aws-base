#--------------------------------------------------------------
# Module: aws/cloudwatch/events/iam_password_expired
# Purpose: Create scheduled EventBridge rule to trigger checks/notifications for IAM password expiration.
# Notes: Schedule defaults to daily at 00:00 UTC; unified tagging applied; future improvement: integrate with IAM credential report age validation.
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
  count = var.is_enabled ? 1 : 0

  region              = local.region
  description         = var.aws_cloudwatch_event_rule.description
  name                = var.aws_cloudwatch_event_rule.name
  schedule_expression = var.aws_cloudwatch_event_rule.schedule_expression
  state               = var.aws_cloudwatch_event_rule.state

  tags = merge(var.tags, { Name = var.aws_cloudwatch_event_rule.name })
}

#--------------------------------------------------------------
# Provides an EventBridge Target resource.
#--------------------------------------------------------------
# NOTE: dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Delivery failures are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_cloudwatch_event_target" "this" {
  count = var.is_enabled ? 1 : 0

  region = local.region
  arn    = var.aws_cloudwatch_event_target.arn
  rule   = aws_cloudwatch_event_rule.this[0].name

  retry_policy {
    maximum_event_age_in_seconds = var.retry_policy.maximum_event_age_in_seconds
    maximum_retry_attempts       = var.retry_policy.maximum_retry_attempts
  }

  depends_on = [
    aws_cloudwatch_event_rule.this
  ]
}
