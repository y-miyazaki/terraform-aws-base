#--------------------------------------------------------------
# Module: aws/chatbot/security/securityhub
# Purpose: Ingest Security Hub findings (non-PASSED, NEW, CRITICAL/HIGH) via EventBridge, notify Slack (SNS + Chatbot) and update findings workflow using Step Functions.
# Notes: Multiple IAM roles/policies for events and step functions; unified tagging applied; when kms_master_key_id is set the caller must grant events.amazonaws.com kms:Decrypt/kms:GenerateDataKey* in the key policy (see variable description); future improvement: externalize Step Functions definition and severity thresholds.
#--------------------------------------------------------------
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
  # Built from the name (not the resource) to avoid a dependency cycle with the execution role.
  state_machine_arn = "arn:aws:states:${local.region}:${data.aws_caller_identity.current.account_id}:stateMachine:${var.name_prefix}security-securityhub-update-findings-sfn"
}

#--------------------------------------------------------------
# IAM Role for EventBridge(Step Functions)
#--------------------------------------------------------------
data "aws_iam_policy_document" "eventbridge_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "eventbridge" {
  count = var.is_enabled ? 1 : 0

  assume_role_policy = data.aws_iam_policy_document.eventbridge_assume_role.json

  force_detach_policies = true
  name                  = "${var.name_prefix}security-securityhub-events-role"

  tags = merge(var.tags, { Name = "${var.name_prefix}security-securityhub-events-role" })
}

resource "aws_iam_role_policy_attachment" "eventbridge" {
  count = var.is_enabled ? 1 : 0

  policy_arn = aws_iam_policy.eventbridge[0].arn
  role       = aws_iam_role.eventbridge[0].name
}

resource "aws_iam_policy" "eventbridge" {
  count = var.is_enabled ? 1 : 0

  name   = "${var.name_prefix}security-securityhub-events-policy"
  policy = data.aws_iam_policy_document.eventbridge[0].json

  tags = merge(var.tags, { Name = "${var.name_prefix}security-securityhub-events-policy" })
}

data "aws_iam_policy_document" "eventbridge" {
  count = var.is_enabled ? 1 : 0

  statement {
    actions = [
      "states:StartExecution",
    ]
    resources = [
      module.step_functions[0].state_machine_arn,
    ]
  }
}

#--------------------------------------------------------------
# IAM Role for Step Functions
#--------------------------------------------------------------
data "aws_iam_policy_document" "step_functions_assume_role" {
  statement {
    actions = [
      "sts:AssumeRole",
    ]
    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "step_functions" {
  count = var.is_enabled ? 1 : 0

  assume_role_policy = data.aws_iam_policy_document.step_functions_assume_role.json

  force_detach_policies = true
  name                  = "${var.name_prefix}security-securityhub-step-functions-role"

  tags = merge(var.tags, { Name = "${var.name_prefix}security-securityhub-step-functions-role" })
}

data "aws_iam_policy_document" "step_functions" {
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogDelivery",
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:DeleteLogDelivery",
      "logs:DescribeLogGroups",
      "logs:DescribeResourcePolicies",
      "logs:GetLogDelivery",
      "logs:ListLogDeliveries",
      "logs:PutLogEvents",
      "logs:PutResourcePolicy",
      "logs:UpdateLogDelivery",
    ]
    resources = [
      "*",
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "securityhub:BatchUpdateFindings",
    ]
    resources = [
      "arn:aws:securityhub:${local.region}:${data.aws_caller_identity.current.account_id}:hub/default",
    ]
  }

  # The execution role needs these permissions when the state machine is encrypted with a customer managed key.
  # The state machine ARN is built from its name because referencing the resource would create a dependency cycle.
  # https://docs.aws.amazon.com/step-functions/latest/dg/encryption-at-rest.html
  dynamic "statement" {
    for_each = var.step_functions_kms_key_arn != null ? [var.step_functions_kms_key_arn] : []

    content {
      sid    = "StateMachineEncryption"
      effect = "Allow"
      actions = [
        "kms:Decrypt",
        "kms:GenerateDataKey",
      ]
      resources = [
        statement.value,
      ]

      condition {
        test     = "StringEquals"
        variable = "kms:EncryptionContext:aws:states:stateMachineArn"
        values   = [local.state_machine_arn]
      }
    }
  }
  # Required for CloudWatch Logs integration of an encrypted state machine.
  dynamic "statement" {
    for_each = var.step_functions_kms_key_arn != null ? [var.step_functions_kms_key_arn] : []

    content {
      sid       = "StateMachineLogsEncryption"
      effect    = "Allow"
      actions   = ["kms:GenerateDataKey"]
      resources = [statement.value]

      condition {
        test     = "StringLike"
        variable = "kms:EncryptionContext:SourceArn"
        values   = ["arn:aws:logs:${local.region}:${data.aws_caller_identity.current.account_id}:*"]
      }
    }
  }
}

resource "aws_iam_policy" "step_functions" {
  count = var.is_enabled ? 1 : 0

  name   = "${var.name_prefix}security-securityhub-step-functions-policy"
  policy = data.aws_iam_policy_document.step_functions.json

  tags = merge(var.tags, { Name = "${var.name_prefix}security-securityhub-step-functions-policy" })
}

resource "aws_iam_role_policy_attachment" "step_functions" {
  count = var.is_enabled ? 1 : 0

  policy_arn = aws_iam_policy.step_functions[0].arn
  role       = aws_iam_role.step_functions[0].name
}

#--------------------------------------------------------------
# CloudWatch event rule
#--------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "securityhub" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "This cloudwatch event used for SecurityHub."
  event_pattern = jsonencode({
    source = [
      "aws.securityhub"
    ]
    detail-type = [
      "Security Hub Findings - Imported"
    ]
    detail = {
      findings = {
        Compliance = {
          Status = [
            {
              anything-but = "PASSED"
            }
          ]
        }
        Severity = {
          Label = [
            "CRITICAL",
            "HIGH"
          ]
        }
        Workflow = {
          Status = [
            "NEW"
          ]
        }
        RecordState = [
          "ACTIVE"
        ]
      }
    }
  })
  name  = "${var.name_prefix}security-securityhub-rule"
  state = "ENABLED"

  tags = merge(var.tags, { Name = "${var.name_prefix}security-securityhub-rule" })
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
      values   = [aws_cloudwatch_event_rule.securityhub[0].arn]
    }
  }
}

resource "aws_sns_topic" "this" {
  count = var.is_enabled ? 1 : 0

  region            = local.region
  kms_master_key_id = var.kms_master_key_id
  name              = "${var.name_prefix}security-securityhub-chatbot-slack-topic"

  tags = merge(var.tags, { Name = "${var.name_prefix}security-securityhub-chatbot-slack-topic" })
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
# - step functions
#--------------------------------------------------------------
# NOTE: dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Delivery failures are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_cloudwatch_event_target" "sns_publish" {
  count = var.is_enabled ? 1 : 0

  region    = local.region
  arn       = aws_sns_topic.this[0].arn
  rule      = aws_cloudwatch_event_rule.securityhub[0].name
  target_id = aws_sns_topic.this[0].name

  retry_policy {
    maximum_event_age_in_seconds = var.retry_policy.maximum_event_age_in_seconds
    maximum_retry_attempts       = var.retry_policy.maximum_retry_attempts
  }
}

# NOTE: dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Delivery failures are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_cloudwatch_event_target" "step_functions" {
  count = var.is_enabled ? 1 : 0

  region   = local.region
  arn      = module.step_functions[0].state_machine_arn
  role_arn = aws_iam_role.eventbridge[0].arn
  rule     = aws_cloudwatch_event_rule.securityhub[0].name

  retry_policy {
    maximum_event_age_in_seconds = var.retry_policy.maximum_event_age_in_seconds
    maximum_retry_attempts       = var.retry_policy.maximum_retry_attempts
  }
}

#--------------------------------------------------------------
# Step Functions for MA
# Terraform module which creates Step Functions on AWS
#--------------------------------------------------------------
module "step_functions" {
  count = var.is_enabled ? 1 : 0

  source = "terraform-aws-modules/step-functions/aws"
  # terraform-aws-modules/step-functions/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-step-functions/releases
  version = "5.1.1"

  create = true
  region = local.region

  cloudwatch_log_group_kms_key_id        = var.cloudwatch_log_group_kms_key_id
  cloudwatch_log_group_name              = "/aws/sfn/${var.name_prefix}securityhub-update-findings-sfn"
  cloudwatch_log_group_retention_in_days = var.cloudwatch_log_group_retention_in_days
  create_role                            = false
  definition = jsonencode({
    Comment = "Update Security Hub findings from NEW to NOTIFIED."
    StartAt = "BatchUpdateFindings"
    States = {
      BatchUpdateFindings = {
        Type = "Task"
        Parameters = {
          FindingIdentifiers = [
            {
              "Id.$"         = "$.detail.findings[0].Id"
              "ProductArn.$" = "$.detail.findings[0].ProductArn"
            }
          ]
          Workflow = {
            Status = "NOTIFIED"
          }
        }
        Resource = "arn:aws:states:::aws-sdk:securityhub:batchUpdateFindings"
        End      = true
        Comment  = "Update Findings \"New\" to \"NOTIFIED\"."
      }
    }
  })
  encryption_configuration = var.step_functions_kms_key_arn != null ? {
    type                              = "CUSTOMER_MANAGED_KMS_KEY"
    kms_key_id                        = var.step_functions_kms_key_arn
    kms_data_key_reuse_period_seconds = 300
  } : {}
  logging_configuration = {
    include_execution_data = true
    level                  = "ERROR"
  }
  name                              = "${var.name_prefix}security-securityhub-update-findings-sfn"
  publish                           = true
  role_arn                          = aws_iam_role.step_functions[0].arn
  service_integrations              = {}
  sfn_state_machine_timeouts        = {}
  trusted_entities                  = []
  type                              = "STANDARD"
  use_existing_cloudwatch_log_group = false
  use_existing_role                 = true
}
