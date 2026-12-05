#--------------------------------------------------------------
# Module: aws/chatbot/security/guardduty
# Purpose: Create EventBridge rule and SNS topic to forward GuardDuty findings to Slack via AWS Chatbot.
# Notes: SNS topic policy allows events.amazonaws.com publish only from the rule of this module (aws:SourceArn); unified tagging applied; when kms_master_key_id is set the caller must grant events.amazonaws.com kms:Decrypt/kms:GenerateDataKey* in the key policy (see variable description); future improvement: add severity filtering and batching.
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

  region      = local.region
  description = "This cloudwatch event used for GuardDuty."
  event_pattern = jsonencode({
    source = [
      "aws.guardduty"
    ]
    detail-type = [
      "GuardDuty Finding"
    ]
  })
  name  = "${var.name_prefix}security-guardduty-rule"
  state = "ENABLED"

  tags = merge(var.tags, { Name = "${var.name_prefix}security-guardduty-rule" })
}

data "aws_iam_policy_document" "sns_topic" {
  count = var.is_enabled ? 1 : 0

  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    actions = [
      "sns:Publish",
    ]
    resources = [
      aws_sns_topic.this[0].arn,
    ]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.this[0].arn]
    }
  }
}

resource "aws_sns_topic" "this" {
  count = var.is_enabled ? 1 : 0

  region            = local.region
  kms_master_key_id = var.kms_master_key_id
  name              = "${var.name_prefix}security-guardduty-chatbot-slack-topic"

  tags = merge(var.tags, { Name = "${var.name_prefix}security-guardduty-chatbot-slack-topic" })
}

resource "aws_sns_topic_policy" "this" {
  count = var.is_enabled ? 1 : 0

  region = local.region
  arn    = aws_sns_topic.this[0].arn
  policy = data.aws_iam_policy_document.sns_topic[0].json
}

#--------------------------------------------------------------
# aws_cloudwatch_event_target
# - sns
#--------------------------------------------------------------
# NOTE: dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Delivery failures are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_cloudwatch_event_target" "sns_publish" {
  count = var.is_enabled ? 1 : 0

  region    = local.region
  arn       = aws_sns_topic.this[0].arn
  rule      = aws_cloudwatch_event_rule.this[0].name
  target_id = aws_sns_topic.this[0].name

  retry_policy {
    maximum_event_age_in_seconds = var.retry_policy.maximum_event_age_in_seconds
    maximum_retry_attempts       = var.retry_policy.maximum_retry_attempts
  }
}
