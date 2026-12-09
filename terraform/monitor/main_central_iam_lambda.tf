#--------------------------------------------------------------
# Create role and policy for Lambda
#--------------------------------------------------------------
#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  aws_iam_policy_lambda = merge(var.common_lambda.aws_iam_policy, {
    name = "${var.name_prefix}${var.common_lambda.aws_iam_policy.name}"
    # Note: logs:CreateLogGroup is intentionally not granted; log groups are created by Terraform.
    # https://advancedweb.hu/how-to-manage-lambda-log-groups-with-terraform/
    policy = jsonencode({
      Version = "2012-10-17"
      Statement = concat([
        {
          Sid    = "AllowCloudWatchLogs"
          Effect = "Allow"
          Action = [
            "logs:CreateLogStream",
            "logs:DescribeLogGroups",
            "logs:DescribeLogStreams",
            "logs:DescribeMetricFilters",
            "logs:FilterLogEvents",
            "logs:PutLogEvents",
          ]
          Resource = [
            "arn:aws:logs:*:${data.aws_caller_identity.current.account_id}:log-group:*",
          ]
        },
        {
          Sid    = "AllowS3ApplicationLog"
          Effect = "Allow"
          Action = [
            "s3:DeleteObject",
            "s3:GetObject",
            "s3:ListBucket",
            "s3:PutObject",
          ]
          Resource = [
            module.s3_application_log.s3_bucket_arn,
            "${module.s3_application_log.s3_bucket_arn}/*"
          ]
        },
        {
          Sid    = "AllowKinesisDataFirehoseCloudwatchLogsProcessor"
          Effect = "Allow"
          Action = [
            "firehose:PutRecordBatch",
          ]
          Resource = [
            "arn:aws:firehose:*:${data.aws_caller_identity.current.account_id}:deliverystream/*"
          ]
        },
        {
          Sid    = "AllowPostgreSQLSlowQuery"
          Effect = "Allow"
          # The other logs:* actions on every log group are granted by AllowCloudWatchLogs.
          Action = [
            "logs:GetLogEvents",
          ]
          Resource = [
            "arn:aws:logs:*:${data.aws_caller_identity.current.account_id}:log-group:/aws/rds/*",
          ]
        },
        {
          Sid    = "AllowDynamoDB"
          Effect = "Allow"
          Action = [
            "dynamodb:DeleteItem",
            "dynamodb:GetItem",
            "dynamodb:PutItem",
          ]
          Resource = [
            "arn:aws:dynamodb:*:${data.aws_caller_identity.current.account_id}:table/${var.name_prefix}monitor-log",
          ]
        },
        # Note: Organizations API access required for account-level metadata in multi-account setups
        {
          Sid    = "AllowOrganizationsDescribeAccount"
          Effect = "Allow"
          Action = [
            "organizations:DescribeAccount",
          ]
          Resource = [
            "arn:aws:organizations::*:account/o-*/*",
          ]
        },
        # Note: Account API access required for account-level metadata in single-account setups
        {
          Sid    = "AllowAccountGetAccountInformation"
          Effect = "Allow"
          Action = [
            "account:GetAccountInformation",
          ]
          Resource = [
            "arn:aws:account::${data.aws_caller_identity.current.account_id}:account",
          ]
        },
        # Note: AWS Support API does not support resource-level permissions
        # TODO: Consider narrowing support:* to the Support API actions the Lambda actually calls
        # (for example support:Describe* and support:RefreshTrustedAdvisorCheck). Not narrowed yet because the Lambda
        # source is not in this repository and the exact API usage has not been confirmed.
        {
          Sid    = "AllowSupports"
          Effect = "Allow"
          Action = [
            "support:*",
          ]
          Resource = [
            "*",
          ]
        }
        ],
        # Note: Read the Slack bot token and the DevOps Agent webhook credentials from Secrets Manager (the secrets of every monitor region).
        [
          {
            Sid    = "AllowSecretsManagerGetSecretValue"
            Action = ["secretsmanager:GetSecretValue"]
            Effect = "Allow"
            Resource = concat(
              [for secret in values(module.secretsmanager_slack) : secret.secret_arn],
              [for secret in values(module.secretsmanager_devops_agent_webhook) : secret.secret_arn],
            )
          },
        ],
        # Note: KMS key access required for decrypting CloudWatch Logs, DynamoDB and Kinesis streams encrypted with the monitor keys.
        # Added only when the monitor KMS keys are created: with kms.monitor.is_enabled = false the key ARNs are null and IAM rejects the policy.
        var.kms["monitor"].is_enabled ? [
          {
            Sid    = "AllowKMSDecrypt"
            Effect = "Allow"
            Action = [
              "kms:Decrypt",
              "kms:GenerateDataKey*",
            ]
            Resource = [for kms_key in values(module.kms_key) : kms_key.key_arn]
          },
      ] : [])
    })
  })
}

module "aws_iam_role_lambda" {
  source = "../../modules/aws/iam/role/lambda"

  aws_iam_policy = local.aws_iam_policy_lambda
  aws_iam_role = merge(var.common_lambda.aws_iam_role, {
    name = "${var.name_prefix}${var.common_lambda.aws_iam_role.name}"
    }
  )
  is_vpc = var.common_lambda.vpc.is_enabled

  tags = var.tags
}
