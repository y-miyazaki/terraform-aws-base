#--------------------------------------------------------------
# Secrets Manager: Slack bot token and AWS DevOps Agent generic webhook credentials
# One secret of each kind per monitor region, read by the Lambda functions at run time.
# The values come from the SOPS file sops/<env>.enc.yaml through an ephemeral resource and are written with the
# write-only argument secret_string_wo, so neither the file contents nor the secret values enter the Terraform state
# (see sops/README.md). The Lambda environment gets only the secret ARNs.
# secret_string_wo_version cannot take an ephemeral value, so the versions (slack.version_unencrypted and devops_agent.version_unencrypted) are keys of the same
# SOPS file that stay in plain text (SOPS leaves keys with the suffix _unencrypted unencrypted) and are read with file(), without decrypting.
# Increment a version after changing the matching secret: Terraform cannot detect a change of a write-only value.
#--------------------------------------------------------------
ephemeral "sops_file" "secrets" {
  source_file = "${path.root}/sops/${var.tags.env}.enc.yaml"
}

locals {
  # Secret names are hierarchical (<name_prefix without trailing hyphen>/<service>/<purpose>, e.g. base/slack/monitor).
  secretsmanager_name_prefix = "${trimsuffix(var.name_prefix, "-")}/"
  secretsmanager_versions    = yamldecode(file("${path.root}/sops/${var.tags.env}.enc.yaml"))
}

module "secretsmanager_slack" {
  for_each = local.monitor_regions

  source = "terraform-aws-modules/secrets-manager/aws"
  # terraform-aws-modules/secrets-manager/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-secrets-manager/releases
  version = "2.2.0"

  description             = "Slack bot token (oauth_access_token) for the alert Lambda functions."
  kms_key_id              = var.kms["monitor"].is_enabled ? module.kms_key[each.key].key_arn : null
  name                    = "${local.secretsmanager_name_prefix}slack/monitor"
  recovery_window_in_days = 7
  region                  = each.value
  secret_string_wo = jsonencode({
    oauth_access_token = yamldecode(ephemeral.sops_file.secrets.raw).slack.oauth_access_token
  })
  secret_string_wo_version = local.secretsmanager_versions.slack.version_unencrypted
  tags                     = var.tags
}

module "secretsmanager_devops_agent_webhook" {
  for_each = local.monitor_regions

  source = "terraform-aws-modules/secrets-manager/aws"
  # terraform-aws-modules/secrets-manager/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-secrets-manager/releases
  version = "2.2.0"

  description = "AWS DevOps Agent generic webhook credentials (url, hmac_secret) for the alert Lambda functions."
  kms_key_id  = var.kms["monitor"].is_enabled ? module.kms_key[each.key].key_arn : null
  # Not <prefix>/devops-agent/webhook: the Agent Space secret of module.devops_agent uses <prefix>/<Agent Space name>/webhook (main_central_devops_agent.tf), which collides when the Agent Space is named devops-agent.
  name                    = "${local.secretsmanager_name_prefix}devops-agent/alert-webhook"
  recovery_window_in_days = 7
  region                  = each.value
  secret_string_wo = jsonencode({
    hmac_secret = yamldecode(ephemeral.sops_file.secrets.raw).devops_agent.webhook_hmac_secret
    url         = yamldecode(ephemeral.sops_file.secrets.raw).devops_agent.webhook_url
  })
  secret_string_wo_version = local.secretsmanager_versions.devops_agent.version_unencrypted
  tags                     = var.tags
}

locals {
  # Lambda environment by monitor region key. SLACK_SECRET_ARN: ARN of the Slack secret (JSON key oauth_access_token).
  slack_secret_environment = {
    for k in keys(local.monitor_regions) : k => { SLACK_SECRET_ARN = module.secretsmanager_slack[k].secret_arn }
  }
  # DEVOPS_AGENT_WEBHOOK_SECRET_ARN: ARN of the webhook secret (JSON keys url, hmac_secret), by monitor region key.
  devops_agent_webhook_secret_environment = {
    for k, v in module.secretsmanager_devops_agent_webhook : k => { DEVOPS_AGENT_WEBHOOK_SECRET_ARN = v.secret_arn }
  }
}
