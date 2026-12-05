#--------------------------------------------------------------
# Module: aws/security/access_analyzer
# Purpose: Create an AWS Access Analyzer to monitor external access to supported resource types.
#
# When type is "ORGANIZATION", checks if an analyzer already exists
# to avoid conflicts with manually or Control Tower created analyzers.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Check if an ORGANIZATION-type analyzer already exists.
# Skips creation if one is found to avoid duplicate resource errors.
# This check is only performed when type is "ORGANIZATION".
#
# Verification command:
#   aws accessanalyzer list-analyzers --type ORGANIZATION
#--------------------------------------------------------------
data "external" "organization_analyzer_exists" {
  count   = var.is_enabled && var.type == "ORGANIZATION" ? 1 : 0
  program = ["bash", "${path.module}/scripts/check_organization_analyzer.sh"]
  query = {
    analyzer_name = var.analyzer_name
    region        = local.region
  }
}

locals {
  organization_analyzer_exists = try(data.external.organization_analyzer_exists[0].result.exists, "false") == "true"
  create                       = var.is_enabled && !(var.type == "ORGANIZATION" && local.organization_analyzer_exists)
}

#--------------------------------------------------------------
# Manages an Access Analyzer Analyzer.
#--------------------------------------------------------------
resource "aws_accessanalyzer_analyzer" "this" {
  count = local.create ? 1 : 0

  region        = local.region
  analyzer_name = var.analyzer_name
  tags          = merge(var.tags, { Name = var.analyzer_name })
  type          = var.type
}

#--------------------------------------------------------------
# Manages Access Analyzer archive rules.
# Created only when this module creates the analyzer.
#--------------------------------------------------------------
resource "aws_accessanalyzer_archive_rule" "this" {
  for_each = local.create ? var.archive_rules : {}

  region        = local.region
  analyzer_name = aws_accessanalyzer_analyzer.this[0].analyzer_name
  rule_name     = each.key

  dynamic "filter" {
    for_each = each.value.filters

    content {
      contains = filter.value.contains
      criteria = filter.key
      eq       = filter.value.eq
      exists   = filter.value.exists == null ? null : tostring(filter.value.exists)
      neq      = filter.value.neq
    }
  }
}
