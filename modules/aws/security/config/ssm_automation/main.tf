#--------------------------------------------------------------
# Module: aws/security/config/ssm_automation
# Purpose: IAM role and policy for SSM Automation remediation runbooks used by Config remediation configurations (e.g., S3 public access block, SG SSH restriction, CloudFront HTTPS enforcement).
# Notes: Statements split per service with resources scoped to the account where the API supports it; tags standardized via locals.
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides an IAM role.
#--------------------------------------------------------------
data "aws_caller_identity" "current" {}

locals {
  remediation_runbooks = [
    "AWS-ConfigureS3BucketVersioning",
    "AWS-DisablePublicAccessForSecurityGroup",
    "AWS-DisableS3BucketPublicReadWrite",
    "AWS-EnableS3BucketEncryption",
    "AWSConfigRemediation-ConfigureS3BucketPublicAccessBlock",
    "AWSConfigRemediation-ConfigureS3PublicAccessBlock",
    "AWSConfigRemediation-EnableCloudFrontViewerPolicyHTTPS",
    "AWSConfigRemediation-RestrictBucketSSLRequestsOnly",
  ]
}

resource "aws_iam_role" "this" {
  count = var.is_enabled ? 1 : 0

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ssm.amazonaws.com"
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

  description           = try(var.aws_iam_role.description, null)
  force_detach_policies = true
  name                  = var.aws_iam_role.name
  path                  = try(var.aws_iam_role.path, "/")

  tags = merge(var.tags, { Name = var.aws_iam_role.name })
}

#--------------------------------------------------------------
# Generates an IAM policy document in JSON format for use with resources that expect policy documents such as aws_iam_policy.
#--------------------------------------------------------------
data "aws_iam_policy_document" "this" {
  count = var.is_enabled ? 1 : 0

  statement {
    # https://docs.aws.amazon.com/service-authorization/latest/reference/list_ssm.html
    # Execution IDs are generated at runtime, so the execution ARN uses a wildcard ID within this account.
    sid    = "AllowSsmAutomationExecution"
    effect = "Allow"
    actions = [
      "ssm:GetAutomationExecution",
      "ssm:StartAutomationExecution",
    ]
    resources = ["arn:aws:ssm:*:${data.aws_caller_identity.current.account_id}:automation-execution/*"]
  }
  statement {
    # Runbooks referenced by the remediation configurations in ../rule/* (target_id). AWS-owned documents have no account ID in the ARN.
    sid    = "AllowSsmAutomationDocument"
    effect = "Allow"
    actions = [
      "ssm:StartAutomationExecution",
    ]
    resources = concat(
      ["arn:aws:ssm:*:${data.aws_caller_identity.current.account_id}:automation-definition/*:*"],
      [for name in local.remediation_runbooks : "arn:aws:ssm:*::document/${name}"],
    )
  }
  statement {
    # for AWS-DisablePublicAccessForSecurityGroup
    sid    = "AllowEc2SecurityGroupRemediation"
    effect = "Allow"
    actions = [
      "ec2:RevokeSecurityGroupIngress",
    ]
    resources = ["arn:aws:ec2:*:${data.aws_caller_identity.current.account_id}:security-group/*"]
  }
  statement {
    # for AWSConfigRemediation-EnableCloudFrontViewerPolicyHTTPS
    sid    = "AllowCloudFrontRemediation"
    effect = "Allow"
    actions = [
      "cloudfront:GetDistribution",
      "cloudfront:GetDistributionConfig",
      "cloudfront:UpdateDistribution",
    ]
    resources = ["arn:aws:cloudfront::${data.aws_caller_identity.current.account_id}:distribution/*"]
  }
  statement {
    # for AWS-ConfigureS3BucketVersioning, AWSConfigRemediation-ConfigureS3BucketPublicAccessBlock,
    # AWSConfigRemediation-RestrictBucketSSLRequestsOnly and AWS-EnableS3BucketEncryption
    sid    = "AllowS3BucketRemediation"
    effect = "Allow"
    actions = [
      "s3:DeleteBucketPolicy",
      "s3:GetBucketPolicy",
      "s3:GetBucketPublicAccessBlock",
      "s3:PutBucketPolicy",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketVersioning",
      "s3:PutEncryptionConfiguration",
    ]
    # S3 bucket names are not known in advance (remediation targets any non-compliant bucket).
    resources = ["arn:aws:s3:::*"]
  }
  statement {
    # for AWSConfigRemediation-ConfigureS3PublicAccessBlock (account-level settings)
    sid    = "AllowS3AccountPublicAccessBlockRemediation"
    effect = "Allow"
    actions = [
      "s3:GetAccountPublicAccessBlock",
      "s3:PutAccountPublicAccessBlock",
    ]
    # Account-level S3 actions do not support resource-level permissions.
    resources = ["*"]
  }
}

#--------------------------------------------------------------
# Provides an IAM policy.
#--------------------------------------------------------------
resource "aws_iam_policy" "this" {
  count = var.is_enabled ? 1 : 0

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
  count = var.is_enabled ? 1 : 0

  policy_arn = aws_iam_policy.this[0].arn
  role       = aws_iam_role.this[0].name
}
