#--------------------------------------------------------------
# OpenID Connect for AWS and GitHub Actions
# Terraform module to configure GitHub Actions as an IAM OIDC identity provider in AWS.
# Allows GitHub Actions workflows to authenticate with AWS without storing long-lived credentials.
# The IAM role ARN to set in GitHub Actions is exposed as the output oidc_github_iam_role_arn.
# ex) oidc_github_iam_role_arn = "arn:aws:iam::{aws_account_id}:role/{iam_role_name}"
#
# SECURITY WARNING: dangerously_attach_admin_policy should be false in production!
# Use least privilege principles and attach only necessary policies.
#--------------------------------------------------------------
module "oidc_github" {
  source = "unfunco/oidc-github/aws"
  # unfunco/oidc-github/aws: EOL not published (semver releases); check before upgrading: https://github.com/unfunco/terraform-aws-oidc-github/releases
  version = "3.1.0"

  create = var.oidc_github.is_enabled

  create_oidc_provider            = var.oidc_github.create_oidc_provider
  dangerously_attach_admin_policy = var.oidc_github.dangerously_attach_admin_policy
  default_subject                 = "*"
  github_subjects                 = var.oidc_github.github_subjects
  iam_role_inline_policies = {
    format("%s%s", var.name_prefix, "oidc-github-inline-policy") = jsonencode({
      Version = "2012-10-17"
      Statement = [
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
      ]
    })
  }
  iam_role_name         = format("%s%s", var.name_prefix, var.oidc_github.iam_role_name)
  iam_role_path         = var.oidc_github.iam_role_path
  iam_role_policy_names = var.oidc_github.iam_role_policy_names

  tags = var.tags
}

output "oidc_github_iam_role_arn" {
  description = "IAM role arn for GitHub actions"
  value       = module.oidc_github.iam_role_arn
}
