#--------------------------------------------------------------
# Module: aws/security/guardduty
# Purpose: Provision and optionally invite member accounts to AWS GuardDuty for continuous threat detection and monitoring.
# Notes: Member invite accepter assumes detector primary account; future improvement: add organization-wide auto-enable and tag standardization (tags local already present).
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Provides a resource to manage a GuardDuty detector.
#--------------------------------------------------------------
resource "aws_guardduty_detector" "this" {
  count = var.is_enabled ? 1 : 0

  region                       = local.region
  enable                       = var.aws_guardduty_detector.enable
  finding_publishing_frequency = var.aws_guardduty_detector.finding_publishing_frequency

  tags = merge(var.tags, { Name = "guardduty-detector" })
}

#--------------------------------------------------------------
# Provides a resource to manage a GuardDuty detector feature (protection plan).
# https://docs.aws.amazon.com/guardduty/latest/APIReference/API_DetectorFeatureConfiguration.html
#--------------------------------------------------------------
resource "aws_guardduty_detector_feature" "this" {
  for_each = var.is_enabled && var.aws_guardduty_detector.enable ? var.aws_guardduty_detector_feature : {}

  region      = local.region
  detector_id = aws_guardduty_detector.this[0].id
  name        = each.key
  status      = each.value.status

  dynamic "additional_configuration" {
    for_each = each.value.additional_configurations

    content {
      name   = additional_configuration.value.name
      status = additional_configuration.value.status
    }
  }
}

#--------------------------------------------------------------
# Provides a resource to manage a GuardDuty member. To accept invitations in member accounts, see the aws_guardduty_invite_accepter resource.
#--------------------------------------------------------------
resource "aws_guardduty_member" "this" {
  for_each = var.is_enabled ? { for member in var.aws_guardduty_member : member.account_id => member } : {}

  region                     = local.region
  account_id                 = each.value.account_id
  detector_id                = aws_guardduty_detector.this[0].id
  disable_email_notification = try(each.value.disable_email_notification, false)
  email                      = each.value.email
  invitation_message         = try(each.value.invitation_message, null)
  invite                     = try(each.value.invite, false)
}

#--------------------------------------------------------------
# Provides a resource to accept a pending GuardDuty invite on creation, ensure the detector has the correct primary account on read, and disassociate with the primary account upon removal.
#--------------------------------------------------------------
resource "aws_guardduty_invite_accepter" "this" {
  count = var.is_enabled && var.master_account_id != null ? 1 : 0

  region            = local.region
  detector_id       = aws_guardduty_detector.this[0].id
  master_account_id = var.master_account_id
}
