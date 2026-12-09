#--------------------------------------------------------------
# Create role and policy for Lambda
#--------------------------------------------------------------
locals {
  aws_iam_role_lambda = merge(var.common_lambda.aws_iam_role, {
    name = "${var.name_prefix}${var.common_lambda.aws_iam_role.name}"
    }
  )
  aws_iam_policy_lambda = merge(var.common_lambda.aws_iam_policy, {
    name = "${var.name_prefix}${var.common_lambda.aws_iam_policy.name}"
    # Note: logs:CreateLogGroup is intentionally not granted; log groups are created by Terraform.
    # https://advancedweb.hu/how-to-manage-lambda-log-groups-with-terraform/
    # AllowBudgets for cost notification .
    # AllowSupports for Trusted Advisor notification.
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
          Sid    = "AllowBudgets"
          Effect = "Allow"
          Action = [
            "ce:GetCostAndUsage",
          ]
          # "*" unless a custom billing view is used; then scope to arn:aws:billing::<account_id>:billingview/<id> (service is billing, not ce).
          Resource = [
            "*",
          ]
        },
        {
          Sid    = "AllowIamPasswordExpired"
          Effect = "Allow"
          Action = [
            "iam:GetUser",
            "iam:ListUsers",
          ]
          Resource = [
            "arn:aws:iam::${data.aws_caller_identity.current.account_id}:*",
          ]
        },
        {
          Sid    = "AllowIamPasswordExpired2"
          Effect = "Allow"
          Action = [
            "iam:GenerateCredentialReport",
            "iam:GetCredentialReport",
          ]
          Resource = [
            "*",
          ]
        },
        {
          Sid    = "AllowKinesisDataFirehoseCloudwatchLogsProcessor"
          Effect = "Allow"
          Action = [
            "firehose:PutRecordBatch",
          ]
          Resource = [
            "arn:aws:firehose:${local.region_global}:${data.aws_caller_identity.current.account_id}:deliverystream/*",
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
        # Note: Read the Slack bot token from Secrets Manager (the secret of every target region).
        [
          {
            Sid      = "AllowSecretsManagerGetSecretValue"
            Action   = ["secretsmanager:GetSecretValue"]
            Effect   = "Allow"
            Resource = [for secret in values(module.secretsmanager_slack) : secret.secret_arn]
          },
        ],
        # Added only when the base KMS keys are created: with kms.base.is_enabled = false there is no key ARN and IAM rejects an empty Resource.
        length(module.kms_key) > 0 ? [
          {
            Sid    = "AllowKMSCloudWatchLogs"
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
  aws_iam_role   = local.aws_iam_role_lambda
  is_vpc         = var.common_lambda.vpc.is_enabled

  tags = var.tags
}
