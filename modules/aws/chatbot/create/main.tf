#--------------------------------------------------------------
# Module: aws/chatbot/create
# Purpose: Configure AWS Chatbot (Slack) channel with IAM role and optional SecurityHub interaction permission.
# Notes: Unified tagging applied to IAM role; future improvement: parameterize additional managed policies and logging level.
#--------------------------------------------------------------
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

resource "aws_chatbot_slack_channel_configuration" "this" {
  region                = local.region
  configuration_name    = "${var.name}-chatbot-config"
  guardrail_policy_arns = var.guardrail_policy_arns
  iam_role_arn          = aws_iam_role.this.arn
  logging_level         = var.logging_level
  slack_channel_id      = var.slack_channel_id
  slack_team_id         = var.slack_team_id
  sns_topic_arns        = var.sns_topic_arns
  tags                  = merge(var.tags, { Name = "${var.name}-chatbot-config" })
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "this" {
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "chatbot.amazonaws.com"
        }
        Action = "sts:AssumeRole"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })

  description           = "IAM role for AWS Q(Chatbot)"
  force_detach_policies = true
  name                  = "${var.name}-chatbot-role"

  tags = merge(var.tags, { Name = "${var.name}-chatbot-role" })
}
data "aws_iam_policy_document" "securityhub" {
  statement {
    sid    = "AllowSecurityHubBatchUpdateFindings"
    effect = "Allow"
    actions = [
      "securityhub:BatchUpdateFindings",
    ]
    resources = ["arn:aws:securityhub:*:${data.aws_caller_identity.current.account_id}:hub/default"]
  }
}

resource "aws_iam_policy" "securityhub" {
  description = "securityhub policy for AWS Q(Chatbot)."
  name        = "${var.name}-chatbot-securityhub-policy"
  policy      = data.aws_iam_policy_document.securityhub.json

  tags = merge(var.tags, { Name = "${var.name}-chatbot-securityhub-policy" })
}

resource "aws_iam_role_policy_attachment" "aws_resource_explorer_read_only_access" {
  policy_arn = "arn:aws:iam::aws:policy/AWSResourceExplorerReadOnlyAccess"
  role       = aws_iam_role.this.name
}

resource "aws_iam_role_policy_attachment" "securityhub" {
  policy_arn = aws_iam_policy.securityhub.arn
  role       = aws_iam_role.this.name
}
