#--------------------------------------------------------------
# IAM role of Lambda for alarm monitoring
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
          Sid    = "AllowBudgetsBedrock"
          Effect = "Allow"
          Action = [
            "bedrock:InvokeModel",
          ]
          Resource = [
            "arn:aws:bedrock:*::foundation-model/*",
          ]
        },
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
        # Note: organizations:ListAccounts does not support resource-level permissions
        {
          Sid    = "AllowOrganizationsListAccounts"
          Effect = "Allow"
          Action = [
            "organizations:ListAccounts",
          ]
          Resource = [
            "*",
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
        # Note: Read the Slack bot token from Secrets Manager.
        [
          {
            Sid      = "AllowSecretsManagerGetSecretValue"
            Action   = ["secretsmanager:GetSecretValue"]
            Effect   = "Allow"
            Resource = [module.secretsmanager_slack.secret_arn]
          },
        ],
        # Note: KMS key access required for writing to CloudWatch Logs encrypted with the root key.
        # Added only when the root KMS key is created: with kms.root.is_enabled = false the key ARN is null and IAM rejects the policy.
        var.kms["root"].is_enabled ? [
          {
            Sid    = "AllowKMSCloudWatchLogs"
            Effect = "Allow"
            Action = [
              "kms:Decrypt",
              "kms:GenerateDataKey*",
            ]
            Resource = [
              module.kms_key["root"].key_arn,
            ]
          },
      ] : [])
    })
  })
}

#--------------------------------------------------------------
# Create role and policy for Lambda
#--------------------------------------------------------------
module "aws_iam_role_lambda" {
  source = "../../../modules/aws/iam/role/lambda"

  aws_iam_policy = local.aws_iam_policy_lambda
  aws_iam_role = merge(var.common_lambda.aws_iam_role, {
    name = "${var.name_prefix}${var.common_lambda.aws_iam_role.name}"
    }
  )
  is_vpc = var.common_lambda.vpc.is_enabled

  tags = var.tags
}
