#--------------------------------------------------------------
# Secrets Manager: Slack bot token
# One secret per target region, read by the Lambda functions at run time.
# The value comes from the SOPS file sops/<env>.enc.yaml through an ephemeral resource and is written with the
# write-only argument secret_string_wo, so neither the file contents nor the secret value enter the Terraform state
# (see sops/README.md). The Lambda environment gets only the secret ARN (SLACK_SECRET_ARN).
# secret_string_wo_version cannot take an ephemeral value, so the version (slack.version_unencrypted) is a key of the same
# SOPS file that stays in plain text (SOPS leaves keys with the suffix _unencrypted unencrypted) and is read with file(), without decrypting.
# Increment it after changing slack.oauth_access_token: Terraform cannot detect a change of a write-only value.
#--------------------------------------------------------------
ephemeral "sops_file" "secrets" {
  source_file = "${path.root}/sops/${var.tags.env}.enc.yaml"
}

module "secretsmanager_slack" {
  for_each = toset(var.region.targets)

  source = "terraform-aws-modules/secrets-manager/aws"
  # terraform-aws-modules/secrets-manager/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-secrets-manager/releases
  version = "2.2.0"

  description             = "Slack bot token (oauth_access_token) for the notification Lambda functions."
  kms_key_id              = local.kms_key_arns[each.value]
  name                    = "${local.secretsmanager_name_prefix}slack/base"
  recovery_window_in_days = 7
  region                  = each.value
  secret_string_wo = jsonencode({
    oauth_access_token = yamldecode(ephemeral.sops_file.secrets.raw).slack.oauth_access_token
  })
  secret_string_wo_version = local.secretsmanager_versions.slack.version_unencrypted
  tags                     = var.tags
}

locals {
  # Secret names are hierarchical (<name_prefix without trailing hyphen>/<service>/<purpose>, e.g. base/slack/base).
  secretsmanager_name_prefix = "${trimsuffix(var.name_prefix, "-")}/"
  secretsmanager_versions    = yamldecode(file("${path.root}/sops/${var.tags.env}.enc.yaml"))
  # Lambda environment by target region. SLACK_SECRET_ARN: ARN of the Slack secret (JSON key oauth_access_token).
  slack_secret_environment = {
    for region in var.region.targets : region => { SLACK_SECRET_ARN = module.secretsmanager_slack[region].secret_arn }
  }
}
