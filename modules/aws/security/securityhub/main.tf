#--------------------------------------------------------------
# Module: aws/security/securityhub
# Purpose: Enable AWS Security Hub, subscribe to selected standards (CIS, PCI), and configure member accounts, product subscriptions, and custom action targets.
# Notes: Tagging is not applied by this module.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Enables Security Hub for this AWS account.
#--------------------------------------------------------------
resource "aws_securityhub_account" "this" {
  count = var.is_enabled ? 1 : 0

  region                    = local.region
  auto_enable_controls      = var.auto_enable_controls
  control_finding_generator = "SECURITY_CONTROL"
  enable_default_standards  = var.enable_default_standards
}

#--------------------------------------------------------------
# Provides a Security Hub member resource.
#--------------------------------------------------------------
resource "aws_securityhub_member" "this" {
  for_each = var.is_enabled ? var.aws_securityhub_member : {}

  region     = local.region
  account_id = each.value.account_id
  email      = each.value.email
  invite     = each.value.invite

  depends_on = [
    aws_securityhub_account.this
  ]
}

#--------------------------------------------------------------
# Subscribes to a Security Hub product.
#--------------------------------------------------------------
resource "aws_securityhub_product_subscription" "this" {
  for_each = var.is_enabled ? var.aws_securityhub_product_subscription : {}

  region      = local.region
  product_arn = each.value.product_arn

  depends_on = [
    aws_securityhub_account.this
  ]
}

#--------------------------------------------------------------
# Subscribes to a Security Hub standard.
# cis-aws-foundations-benchmark
#--------------------------------------------------------------
resource "aws_securityhub_standards_subscription" "cis_aws_foundations_benchmark" {
  count = var.is_enabled && var.enabled_cis_aws_foundations_benchmark ? 1 : 0

  region        = local.region
  standards_arn = "arn:aws:securityhub:${local.region}::standards/cis-aws-foundations-benchmark/v/${var.cis_aws_foundations_benchmark_version}"

  depends_on = [
    aws_securityhub_account.this
  ]
}

#--------------------------------------------------------------
# Subscribes to a Security Hub standard.
# pci-dss
#--------------------------------------------------------------
resource "aws_securityhub_standards_subscription" "pci_dss" {
  count = var.is_enabled && var.enabled_pci_dss ? 1 : 0

  region        = local.region
  standards_arn = "arn:aws:securityhub:${local.region}::standards/pci-dss/v/${var.pci_dss_version}"

  depends_on = [
    aws_securityhub_account.this
  ]
}

#--------------------------------------------------------------
# Creates Security Hub custom action.
#--------------------------------------------------------------
resource "aws_securityhub_action_target" "this" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = var.aws_securityhub_action_target.description
  identifier  = var.aws_securityhub_action_target.identifier
  name        = var.aws_securityhub_action_target.name

  depends_on = [
    aws_securityhub_account.this
  ]
}
