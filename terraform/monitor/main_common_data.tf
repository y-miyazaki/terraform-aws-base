#--------------------------------------------------------------
# my account id/region
#--------------------------------------------------------------
data "aws_caller_identity" "current" {}

#--------------------------------------------------------------
# for CloudFront
#--------------------------------------------------------------
data "aws_canonical_user_id" "current" {}
data "aws_cloudfront_log_delivery_canonical_user_id" "current" {}

#--------------------------------------------------------------
# SOPS
# Secrets of this environment (not kept in tfvars). The file is encrypted with the KMS key
# alias/base-sops-key created by scripts/terraform/aws/init_sops_kms.sh; see sops/README.md.
# NOTE: The decrypted values of a data source are stored in the state (sensitive, but not hidden),
# so keep the state backend encrypted and access-controlled.
#--------------------------------------------------------------
data "sops_file" "secrets" {
  source_file = "${path.root}/sops/${var.tags.env}.enc.yaml"
}

locals {
  sops_secrets = yamldecode(data.sops_file.secrets.raw)
  # Common Slack bot token of the alert Lambda functions.
  slack_oauth_access_token = local.sops_secrets.slack.oauth_access_token
}
