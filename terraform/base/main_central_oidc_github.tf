#--------------------------------------------------------------
# OpenID Connect for AWS and GitHub Actions
# Terraform module to configure GitHub Actions as an IAM OIDC identity provider in AWS.
# Allows GitHub Actions workflows to authenticate with AWS without storing long-lived credentials.
# The target ARN is output(oidc_github_iam_role_arn) for the target ARN.
# ex) oidc_github_iam_role_arn = "arn:aws:iam::{aws_account_id}:role/{iam_role_name}"
#
# SECURITY WARNING: dangerously_attach_admin_policy should be false in production!
# Use least privilege principles and attach only necessary policies.
#--------------------------------------------------------------
locals {
  # Deny deleting log data (objects and buckets) from the GitHub Actions role to prevent log tampering.
  # Covers every "<name_prefix>aws-log-*" bucket (common, application, cloudtrail, ...) in this account.
  oidc_github_deny_delete_log_statement = {
    Action = [
      "s3:DeleteBucket",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
    ]
    Effect = "Deny"
    Resource = [
      "arn:aws:s3:::${var.name_prefix}aws-log-*",
      "arn:aws:s3:::${var.name_prefix}aws-log-*/*",
    ]
    Sid = "DenyDeleteLogBuckets"
  }
}

module "oidc_github" {
  for_each = var.oidc_github.settings

  source = "unfunco/oidc-github/aws"
  # unfunco/oidc-github/aws 3.1.0: EOL not published (semver releases); check before upgrading: https://github.com/unfunco/terraform-aws-oidc-github/releases
  version = "3.1.0"

  create = var.oidc_github.is_enabled

  create_oidc_provider            = each.value.create_oidc_provider
  dangerously_attach_admin_policy = each.value.dangerously_attach_admin_policy
  default_subject                 = "*"
  github_subjects                 = each.value.github_subjects
  iam_role_inline_policies = {
    # {account_id} in the policy is replaced with the current AWS account ID.
    format("%s%s%s%s", var.name_prefix, "oidc-github-", each.key, "-inline-policy") = replace(
      jsonencode({
        Version = each.value.iam_role_inline_policies.Version
        Statement = concat(
          each.value.iam_role_inline_policies.Statement,
          [local.oidc_github_deny_delete_log_statement],
        )
      }),
      "{account_id}",
      data.aws_caller_identity.current.account_id
    )
  }
  iam_role_name         = format("%s%s", var.name_prefix, each.value.iam_role_name)
  iam_role_path         = each.value.iam_role_path
  iam_role_policy_names = each.value.iam_role_policy_names

  tags = var.tags
}
