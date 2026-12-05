#--------------------------------------------------------------
# Module: aws/security/config/rule/acm
# Purpose: Deploy AWS Config rule to check ACM certificate expiration thresholds.
# Notes: Optional API Gateway logging rule commented; future improvement: parameterize inclusion of additional managed rules.
#--------------------------------------------------------------
#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region      = coalesce(var.region, data.aws_region.current.region)
  name_prefix = var.name_prefix == "" ? "" : "${trimsuffix(var.name_prefix, "-")}-"
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
resource "aws_config_config_rule" "acm_certificate_expiration_check" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks whether ACM Certificates in your account are marked for expiration within the specified number of days. Certificates provided by ACM are automatically renewed. ACM does not automatically renew certificates that you import."
  name        = "${local.name_prefix}acm-certificate-expiration-check"
  tags        = merge(var.tags, { Name = "${local.name_prefix}acm-certificate-expiration-check" })

  source {
    owner             = "AWS"
    source_identifier = "ACM_CERTIFICATE_EXPIRATION_CHECK"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
# resource "aws_config_config_rule" "api-gw-execution-logging-enabled" {
#   count       = var.is_enabled ? 1 : 0
#
#   name        = "${local.name_prefix}api-gw-execution-logging-enabled"
#   description = "Checks that all methods in Amazon API Gateway stage has logging enabled. The rule is NON_COMPLIANT if logging is not enabled. The rule is NON_COMPLIANT if loggingLevel is neither ERROR nor INFO."
#   source {
#     owner             = "AWS"
#     source_identifier = "API_GW_EXECUTION_LOGGING_ENABLED"
#   }
#   tags = var.tags
# }
