#--------------------------------------------------------------
# Module: aws/synthetics_canary
# Purpose: Deploy a CloudWatch Synthetics Canary with optional IAM role, VPC config, schedule, run configuration, and environment variable management via local-exec.
# Notes: Env variable updates handled by terraform_data + AWS CLI; future enhancement: replace local-exec with native provider support when available and support multiple canaries.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  # Passed to the AWS CLI through the provisioner environment (never interpolated into the shell string).
  canary_run_config_json = jsonencode({
    ActiveTracing        = var.aws_synthetics_canary.run_config[0].active_tracing
    EnvironmentVariables = var.aws_synthetics_canary.env
    MemoryInMB           = var.aws_synthetics_canary.run_config[0].memory_in_mb
    TimeoutInSeconds     = var.aws_synthetics_canary.run_config[0].timeout_in_seconds
  })
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
resource "aws_iam_role" "this" {
  count = var.is_enabled && var.aws_synthetics_canary.execution_role_arn == null ? 1 : 0

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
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
# Generates an IAM policy document in JSON format for use with resources that expect policy documents such as aws_iam_policy.
#--------------------------------------------------------------
#tfsec:ignore:AWS099
data "aws_iam_policy_document" "this" {
  count = var.is_enabled && var.aws_synthetics_canary.execution_role_arn == null ? 1 : 0

  statement {
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
    ]
    resources = [
      "${var.s3_bucket_arn}/*/canary/${local.region}/${var.aws_synthetics_canary.name}/*"
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "s3:GetBucketLocation",
    ]
    resources = [
      var.s3_bucket_arn
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
      "logs:PutLogEvents",
    ]
    resources = [
      "arn:aws:logs:${local.region}:${var.account_id}:log-group:/aws/lambda/cwsyn-${var.aws_synthetics_canary.name}-*"
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "ec2:CreateNetworkInterface",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DeleteNetworkInterface",
      "ec2:AssignPrivateIpAddresses",
      "ec2:UnassignPrivateIpAddresses",
      "s3:ListAllMyBuckets",
      "xray:PutTraceSegments",
    ]
    resources = [
      "*",
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "cloudwatch:PutMetricData",
    ]
    resources = [
      "*",
    ]
    condition {
      test     = "StringEquals"
      variable = "cloudwatch:namespace"
      values   = ["CloudWatchSynthetics"]
    }
  }
}

#--------------------------------------------------------------
# Provides an IAM policy.
#--------------------------------------------------------------
resource "aws_iam_policy" "this" {
  count = var.is_enabled && var.aws_synthetics_canary.execution_role_arn == null ? 1 : 0

  description = try(var.aws_iam_policy.description, null)
  name        = var.aws_iam_policy.name
  path        = try(var.aws_iam_policy.path, "/")
  policy      = data.aws_iam_policy_document.this[0].json

  tags = merge(var.tags, { Name = var.aws_iam_policy.name })
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM role
#--------------------------------------------------------------
resource "aws_iam_role_policy_attachment" "this" {
  count = var.is_enabled && var.aws_synthetics_canary.execution_role_arn == null ? 1 : 0

  policy_arn = aws_iam_policy.this[0].arn
  role       = aws_iam_role.this[0].name
}

#--------------------------------------------------------------
# Provides a Synthetics Canary resource.
#--------------------------------------------------------------
resource "aws_synthetics_canary" "this" {
  count = var.is_enabled ? 1 : 0

  region                   = local.region
  artifact_s3_location     = var.aws_synthetics_canary.artifact_s3_location
  execution_role_arn       = var.aws_synthetics_canary.execution_role_arn == null ? aws_iam_role.this[0].arn : var.aws_synthetics_canary.execution_role_arn
  failure_retention_period = try(var.aws_synthetics_canary.failure_retention_period, null)
  handler                  = var.aws_synthetics_canary.handler
  name                     = var.aws_synthetics_canary.name
  runtime_version          = var.aws_synthetics_canary.runtime_version
  s3_bucket                = try(var.aws_synthetics_canary.s3_bucket, null)
  s3_key                   = try(var.aws_synthetics_canary.s3_key, null)
  s3_version               = try(var.aws_synthetics_canary.s3_version, null)
  start_canary             = try(var.aws_synthetics_canary.start_canary, null)
  success_retention_period = try(var.aws_synthetics_canary.success_retention_period, null)
  tags                     = merge(var.tags, { Name = var.aws_synthetics_canary.name })
  zip_file                 = try(var.aws_synthetics_canary.zip_file, null)

  dynamic "schedule" {
    for_each = try(var.aws_synthetics_canary.schedule, [])

    content {
      expression          = try(schedule.value.expression, null)
      duration_in_seconds = try(schedule.value.duration_in_seconds, null)
    }
  }
  dynamic "vpc_config" {
    for_each = try(var.aws_synthetics_canary.vpc_config, [])

    content {
      subnet_ids         = try(vpc_config.value.subnet_ids, null)
      security_group_ids = try(vpc_config.value.security_group_ids, null)
    }
  }
  dynamic "run_config" {
    for_each = try(var.aws_synthetics_canary.run_config, [])

    content {
      timeout_in_seconds = try(run_config.value.timeout_in_seconds, null)
      memory_in_mb       = try(run_config.value.memory_in_mb, null)
      active_tracing     = try(run_config.value.active_tracing, null)
    }
  }
  dynamic "artifact_config" {
    for_each = try(var.aws_synthetics_canary.artifact_config, [])

    content {
      dynamic "s3_encryption" {
        for_each = try(artifact_config.value.s3_encryption, [])

        content {
          encryption_mode = try(s3_encryption.value.encryption_mode, null)
          kms_key_arn     = try(s3_encryption.value.kms_key_arn, null)
        }
      }
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.this
  ]
}

resource "terraform_data" "add_environment_variables_to_canary" {
  count = var.is_enabled ? 1 : 0

  # Run this command again whenever any of the run-config parameters change
  triggers_replace = {
    timeout_in_seconds = tostring(var.aws_synthetics_canary.run_config[0].timeout_in_seconds)
    memory_in_mb       = tostring(var.aws_synthetics_canary.run_config[0].memory_in_mb)
    active_tracing     = tostring(var.aws_synthetics_canary.run_config[0].active_tracing)
    # Trigger values must be strings; a hash avoids exposing the environment variable values in the trigger map.
    env = sha256(jsonencode(var.aws_synthetics_canary.env))
  }
  provisioner "local-exec" {
    command     = "aws synthetics update-canary --region \"$CANARY_REGION\" --name \"$CANARY_NAME\" --run-config \"$CANARY_RUN_CONFIG\""
    interpreter = ["/bin/bash", "-c"]
    environment = {
      CANARY_NAME       = var.aws_synthetics_canary.name
      CANARY_REGION     = local.region
      CANARY_RUN_CONFIG = local.canary_run_config_json
    }
  }

  depends_on = [aws_synthetics_canary.this]
}
