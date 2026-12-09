#--------------------------------------------------------------
# Module: aws/iam/role/chatbot
# Purpose: Create IAM role for AWS Chatbot (Slack) with optional SecurityHub update permissions.
# Notes: Unified tagging applied; future improvement: parameterize additional managed policies.
#--------------------------------------------------------------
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
data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "securityhub" {
  statement {
    sid    = "AllowSecurityHubBatchUpdateFindings"
    effect = "Allow"
    actions = [
      "securityhub:BatchUpdateFindings",
    ]
    # BatchUpdateFindings requires the hub resource type; only the default hub exists. The Region stays "*" because the role is global (IAM).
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
