#--------------------------------------------------------------
# IAM Identity Center
# Manages groups, users, permission sets and account assignments with the aws-ia module.
# Disabled by default (identity_center.is_enabled = false). Existing Identity Center
# objects are not imported; reference them with existing_permission_sets / existing_sso_groups.
# New permission sets create AWSReservedSSO_* roles in the target accounts, which the
# CloudWatch.4 event exclusions already cover.
#--------------------------------------------------------------
module "identity_center" {
  source = "aws-ia/iam-identity-center/aws"
  # aws-ia/iam-identity-center/aws 1.0.4: EOL not published (semver releases); check before upgrading: https://github.com/aws-ia/terraform-aws-iam-identity-center/releases
  version = "1.0.4"

  count = var.identity_center.is_enabled ? 1 : 0

  account_assignments      = var.identity_center.account_assignments
  existing_permission_sets = var.identity_center.existing_permission_sets
  existing_sso_groups      = var.identity_center.existing_sso_groups
  permission_sets          = var.identity_center.permission_sets
  sso_groups               = var.identity_center.sso_groups
  sso_users                = var.identity_center.sso_users
}
