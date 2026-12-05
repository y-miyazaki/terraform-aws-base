#--------------------------------------------------------------
# Module: aws/iam/role/ecs
# Purpose: Create IAM roles for ECS service, ECS task execution, and EventBridge run-task trigger with necessary policies and attachments.
# Notes: Unified tagging applied; future improvement: restrict wildcard permissions and parameterize managed policy ARNs; consider least-privilege for RunTask.
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
data "aws_caller_identity" "current" {}

resource "aws_iam_role" "ecs" {
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  description           = try(var.aws_iam_role.ecs.description, null)
  force_detach_policies = true
  name                  = var.aws_iam_role.ecs.name
  path                  = try(var.aws_iam_role.ecs.path, "/")

  tags = merge(var.tags, { Name = var.aws_iam_role.ecs.name })
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM role
# policy attach: AmazonEC2ContainerServiceRole
#--------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "ecs" {
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEC2ContainerServiceRole"
  role       = aws_iam_role.ecs.name
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "ecs_tasks" {
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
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

  description           = try(var.aws_iam_role.ecs_tasks.description, null)
  force_detach_policies = true
  name                  = var.aws_iam_role.ecs_tasks.name
  path                  = try(var.aws_iam_role.ecs_tasks.path, "/")

  tags = merge(var.tags, { Name = var.aws_iam_role.ecs_tasks.name })
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM role
# policy attach: AmazonECSTaskExecutionRolePolicy
#--------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "ecs_tasks" {
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
  role       = aws_iam_role.ecs_tasks.name
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "events" {
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "events.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  description           = try(var.aws_iam_role.events.description, null)
  force_detach_policies = true
  name                  = try(var.aws_iam_role.events.name)
  path                  = try(var.aws_iam_role.events.path, "/")

  tags = merge(var.tags, { Name = try(var.aws_iam_role.events.name) })
}

#--------------------------------------------------------------
# Generates an IAM policy document in JSON format for use with resources that expect policy documents such as aws_iam_policy.
#--------------------------------------------------------------
#tfsec:ignore:aws-iam-no-policy-wildcards
data "aws_iam_policy_document" "this" {
  statement {
    effect = "Allow"
    actions = [
      "ecs:RunTask"
    ]
    resources = ["*"]
  }
  statement {
    effect = "Allow"
    actions = [
      "iam:PassRole"
    ]
    resources = [
      aws_iam_role.ecs_tasks.arn,
    ]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

#--------------------------------------------------------------
# Provides an IAM policy.
#--------------------------------------------------------------
#tfsec:ignore:AWS099
resource "aws_iam_policy" "events" {
  description = try(var.aws_iam_policy.events.description, null)
  name        = try(var.aws_iam_policy.events.name)
  path        = try(var.aws_iam_policy.events.path, "/")
  policy      = data.aws_iam_policy_document.this.json

  tags = merge(var.tags, { Name = try(var.aws_iam_policy.events.name) })
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM role
# policy attach: ECS runtask
#--------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "events" {
  policy_arn = aws_iam_policy.events.arn
  role       = aws_iam_role.events.name
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM role
# events.amazonaws.com role adds CloudWatchLogsFullAccess policy
#--------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "cloudwatch_logs" {
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchLogsFullAccess"
  role       = aws_iam_role.events.name
}
