#--------------------------------------------------------------
# Secrets Manager: Slack bot tokens
# slack: bot token of the alert Lambda functions (budgets, CloudTrail), read by the functions at run time.
# jit_access_slack: bot token, signing secret and optional Workflow Builder shared secret of the Slack app of the JIT access system, read by its Lambda function at run time.
# The values come from the SOPS file sops/root.enc.yaml through an ephemeral resource and are written with the
# write-only argument secret_string_wo, so neither the file contents nor the secret values enter the Terraform state
# (see sops/README.md). The Lambda environment gets only the secret ARN (SLACK_SECRET_ARN).
# secret_string_wo_version cannot take an ephemeral value, so the versions (slack.version_unencrypted and jit_access.version_unencrypted)
# are keys of the same SOPS file that stay in plain text (SOPS leaves keys with the suffix _unencrypted unencrypted) and are read with file(),
# without decrypting. Increment a version after changing the matching values: Terraform cannot detect a change of a write-only value.
#--------------------------------------------------------------
ephemeral "sops_file" "secrets" {
  source_file = "${path.root}/sops/root.enc.yaml"
}

locals {
  # Secret names are hierarchical (<name_prefix without trailing hyphen>/<service>/<purpose>, e.g. base/slack/root).
  secretsmanager_name_prefix = "${trimsuffix(var.name_prefix, "-")}/"
  secretsmanager_versions    = yamldecode(file("${path.root}/sops/root.enc.yaml"))
  # Lambda environment. SLACK_SECRET_ARN: ARN of the Slack secret (JSON key oauth_access_token).
  slack_secret_environment = { SLACK_SECRET_ARN = module.secretsmanager_slack.secret_arn }
}

module "secretsmanager_slack" {
  source = "terraform-aws-modules/secrets-manager/aws"
  # terraform-aws-modules/secrets-manager/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-secrets-manager/releases
  version = "2.2.0"

  description             = "Slack bot token (oauth_access_token) for the alert Lambda functions."
  kms_key_id              = var.kms["root"].is_enabled ? module.kms_key["root"].key_arn : null
  name                    = "${local.secretsmanager_name_prefix}slack/root"
  recovery_window_in_days = 7
  region                  = var.region.primary
  secret_string_wo = jsonencode({
    oauth_access_token = yamldecode(ephemeral.sops_file.secrets.raw).slack.oauth_access_token
  })
  secret_string_wo_version = local.secretsmanager_versions.slack.version_unencrypted
  tags                     = var.tags
}

module "secretsmanager_jit_access_slack" {
  count = var.jit_access.is_enabled ? 1 : 0

  source = "terraform-aws-modules/secrets-manager/aws"
  # terraform-aws-modules/secrets-manager/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-secrets-manager/releases
  version = "2.2.0"

  description             = "Slack app credentials (bot_token, signing_secret, optional workflow_secret) of the JIT access Lambda function."
  kms_key_id              = var.kms["root"].is_enabled ? module.kms_key["root"].key_arn : null
  name                    = "${local.secretsmanager_name_prefix}jit-access/slack"
  recovery_window_in_days = 7
  region                  = var.region.primary
  # workflow_secret is optional in the SOPS file: the JSON key is added only when it is set and not empty (the Lambda function reads it when jit_access.slack.workflow_enabled = true).
  secret_string_wo = jsonencode(merge(
    {
      bot_token      = yamldecode(ephemeral.sops_file.secrets.raw).jit_access.bot_token
      signing_secret = yamldecode(ephemeral.sops_file.secrets.raw).jit_access.signing_secret
    },
    { for k, v in { workflow_secret = try(yamldecode(ephemeral.sops_file.secrets.raw).jit_access.workflow_secret, "") } : k => v if v != "" },
  ))
  secret_string_wo_version = local.secretsmanager_versions.jit_access.version_unencrypted
  tags                     = var.tags
}
