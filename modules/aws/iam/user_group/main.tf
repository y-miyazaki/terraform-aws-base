#--------------------------------------------------------------
# Module: aws/iam/user_group
# Purpose: Manage IAM users, groups, MFA enforcement, group memberships, and optional custom/managed policies.
# Notes: MFA base policy applied conditionally; PGP key is a required input; future improvement: add variable validation for policy blocks.
#--------------------------------------------------------------
#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  group = var.is_enabled ? flatten([
    for group, group_property in var.group : {
      group           = group
      users           = group_property.users
      policy_document = group_property.policy_document
      is_enabled_mfa  = group_property.is_enabled_mfa
    }
    ]
  ) : []
  group_policy_arns = var.is_enabled ? flatten([
    for group, group_property in var.group : [
      for key, policy in group_property.policy : {
        group      = group
        policy_arn = policy.policy_arn
        key        = key
      }
    ]
  ]) : []
}

#--------------------------------------------------------------
# Provides an IAM user.
#--------------------------------------------------------------
resource "aws_iam_user" "this" {
  for_each = var.is_enabled ? var.user : {}

  force_destroy = false
  name          = each.key
  path          = "/"
  tags          = merge(var.tags, { Name = each.key })
}

#--------------------------------------------------------------
# Manages an IAM User Login Profile with limited support for password creation during Terraform resource creation. Uses PGP to encrypt the password for safe transport to the user. PGP keys can be obtained from Keybase.
#--------------------------------------------------------------
resource "aws_iam_user_login_profile" "this" {
  for_each = var.is_enabled ? { for k, v in var.user : k => v if v.is_console_access } : {}

  password_reset_required = true
  pgp_key                 = var.pgp_key
  user                    = each.key

  lifecycle {
    # Check this following document.
    # https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_user_login_profile#import
    ignore_changes = [
      password_length,
      password_reset_required,
      pgp_key,
    ]
  }

  depends_on = [
    aws_iam_user.this,
  ]
}

#--------------------------------------------------------------
# IAM Group for administrator
#--------------------------------------------------------------
resource "aws_iam_group" "this" {
  for_each = { for group in local.group : group.group => group }

  name = each.value.group
  path = "/"
}

#--------------------------------------------------------------
# IAM Group Mapping
#--------------------------------------------------------------
resource "aws_iam_group_membership" "this" {
  for_each = { for group in local.group : group.group => group }

  group = each.value.group
  name  = "${each.key}-membership"
  users = each.value.users

  depends_on = [
    aws_iam_group.this,
    aws_iam_user.this,
  ]
}

#--------------------------------------------------------------
# Provides an IAM policy.
#--------------------------------------------------------------
#tfsec:ignore:AWS099
resource "aws_iam_policy" "this" {
  count = var.is_enabled ? 1 : 0

  name = "${var.name_prefix}iam-group-base-policy"
  path = "/"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowAllUsersToListAccounts"
        Effect = "Allow"
        Action = [
          "iam:ListAccountAliases",
          "iam:ListUsers",
          "iam:ListVirtualMFADevices",
          "iam:GetAccountPasswordPolicy",
          "iam:GetAccountSummary",
        ]
        Resource = [
          "*",
        ]
      },
      {
        Sid    = "AllowIndividualUserToSeeAndManageOnlyTheirOwnAccountInformation"
        Effect = "Allow"
        Action = [
          "iam:ChangePassword",
          "iam:CreateAccessKey",
          "iam:CreateLoginProfile",
          "iam:DeleteAccessKey",
          "iam:DeleteLoginProfile",
          "iam:GetLoginProfile",
          "iam:ListAccessKeys",
          "iam:UpdateAccessKey",
          "iam:UpdateLoginProfile",
          "iam:ListSigningCertificates",
          "iam:DeleteSigningCertificate",
          "iam:UpdateSigningCertificate",
          "iam:UploadSigningCertificate",
          "iam:ListSSHPublicKeys",
          "iam:GetSSHPublicKey",
          "iam:DeleteSSHPublicKey",
          "iam:UpdateSSHPublicKey",
          "iam:UploadSSHPublicKey",
        ]
        Resource = [
          "arn:aws:iam::*:user/$${aws:username}",
        ]
      },
      {
        Sid    = "AllowIndividualUserToListOnlyTheirOwnMFA"
        Effect = "Allow"
        Action = [
          "iam:ListMFADevices",
        ]
        Resource = [
          "arn:aws:iam::*:mfa/*",
          "arn:aws:iam::*:user/$${aws:username}"
        ]
      },
      # NOTE: The virtual MFA device resource is `mfa/*` on purpose; do not narrow it to `mfa/$${aws:username}`.
      # - Per the Service Authorization Reference, only iam:DeleteVirtualMFADevice is authorized on the `mfa` resource;
      #   iam:EnableMFADevice, iam:ResyncMFADevice and iam:DeactivateMFADevice are authorized on the `user` resource
      #   (`user/$${aws:username}` below), so narrowing `mfa/*` would not restrict those three actions.
      # - Users can give a virtual MFA device any name (e.g. in the console), so `mfa/$${aws:username}` would stop a user
      #   from deleting a device whose name differs from the user name (for example one left unassigned).
      # - Kept in line with the AWS-documented self-service MFA policy.
      {
        Sid    = "AllowIndividualUserToManageTheirOwnMFA"
        Effect = "Allow"
        Action = [
          "iam:CreateVirtualMFADevice",
          "iam:DeleteVirtualMFADevice",
          "iam:EnableMFADevice",
          "iam:ResyncMFADevice",
        ]
        Resource = [
          "arn:aws:iam::*:mfa/*",
          "arn:aws:iam::*:user/$${aws:username}"
        ]
      },
      {
        Sid    = "AllowIndividualUserToDeactivateOnlyTheirOwnMFAOnlyWhenUsingMFA"
        Effect = "Allow"
        Action = [
          "iam:DeactivateMFADevice",
        ]
        Resource = [
          "arn:aws:iam::*:mfa/*",
          "arn:aws:iam::*:user/$${aws:username}"
        ]
        Condition = {
          Bool = {
            "aws:MultiFactorAuthPresent" = "true"
          }
        }
      },
      {
        Sid    = "BlockMostAccessUnlessSignedInWithMFA"
        Effect = "Deny"
        NotAction = [
          "iam:CreateVirtualMFADevice",
          "iam:DeleteVirtualMFADevice",
          "iam:ListVirtualMFADevices",
          "iam:EnableMFADevice",
          "iam:ResyncMFADevice",
          "iam:ListAccountAliases",
          "iam:ListUsers",
          "iam:ListSSHPublicKeys",
          "iam:ListAccessKeys",
          "iam:ListServiceSpecificCredentials",
          "iam:ListMFADevices",
          "iam:GetAccountSummary",
          "sts:GetSessionToken",
          "iam:CreateLoginProfile",
          "iam:ChangePassword"
        ]
        Resource = [
          "*",
        ]
        Condition = {
          BoolIfExists = {
            "aws:MultiFactorAuthPresent" = "false"
          }
        }
      }
    ]
  })

  tags = merge(var.tags, { Name = "${var.name_prefix}iam-group-base-policy" })
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM group
#--------------------------------------------------------------
resource "aws_iam_group_policy_attachment" "mfa" {
  for_each = {

    for group in local.group : group.group => group if(try(group.is_enabled_mfa, true))
  }

  group      = each.value.group
  policy_arn = aws_iam_policy.this[0].arn

  depends_on = [
    aws_iam_group.this,
    aws_iam_policy.this,
  ]
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM group
#--------------------------------------------------------------
resource "aws_iam_group_policy_attachment" "this" {
  for_each = {

    for tm in local.group_policy_arns : "${tm.group}-${tm.key}" => tm
  }

  group      = each.value.group
  policy_arn = each.value.policy_arn

  depends_on = [
    aws_iam_group.this,
  ]
}

#--------------------------------------------------------------
# Generates an IAM policy document in JSON format for use with resources that expect policy documents such as aws_iam_policy.
#--------------------------------------------------------------
data "aws_iam_policy_document" "custom" {
  for_each = {

    for group in local.group : group.group => group if(group.policy_document != null)
  }

  dynamic "statement" {
    for_each = try(each.value.policy_document.statement, [])

    content {
      sid           = try(statement.value.sid, null)
      effect        = try(statement.value.effect, null)
      actions       = try(statement.value.actions, null)
      not_actions   = try(statement.value.not_actions, null)
      resources     = try(statement.value.resources, null)
      not_resources = try(statement.value.not_resources, null)
      dynamic "principals" {
        for_each = try(statement.value.principals, [])

        content {
          type        = try(principals.value.type, null)
          identifiers = try(principals.value.identifiers, null)
        }
      }
      dynamic "not_principals" {
        for_each = try(statement.value.not_principals, [])

        content {
          type        = try(not_principals.value.type, null)
          identifiers = try(not_principals.value.identifiers, null)
        }
      }
      dynamic "condition" {
        for_each = try(statement.value.condition, [])

        content {
          test     = try(condition.value.test, null)
          variable = try(condition.value.variable, null)
          values   = try(condition.value.values, null)
        }
      }
    }
  }
}

#--------------------------------------------------------------
# Provides an IAM policy.
#--------------------------------------------------------------
resource "aws_iam_policy" "custom" {
  for_each = {

    for group in local.group : group.group => group if(group.policy_document != null)
  }

  description = try(each.value.policy_document.description, null)
  name        = "${var.name_prefix}${try(each.value.policy_document.name, null)}"
  #   name_prefix = var.name_prefix
  path   = try(each.value.policy_document.path, "/")
  policy = data.aws_iam_policy_document.custom[each.key].json

  tags = merge(var.tags, { Name = "${var.name_prefix}${try(each.value.policy_document.name, null)}" })

  depends_on = [
    aws_iam_group.this,
  ]
}

#--------------------------------------------------------------
# Attaches a Managed IAM Policy to an IAM group
#--------------------------------------------------------------
resource "aws_iam_group_policy_attachment" "custom" {
  for_each = {

    for group in local.group : group.group => group if(group.policy_document != null)
  }

  group      = each.value.group
  policy_arn = aws_iam_policy.custom[each.key].arn

  depends_on = [
    aws_iam_group.this,
  ]
}

#--------------------------------------------------------------
# Provides an IAM access key. This is a set of credentials that allow API requests to be made as an IAM user.
#--------------------------------------------------------------
resource "aws_iam_access_key" "this" {
  for_each = var.is_enabled ? { for k, v in var.user : k => v if v.is_access_key } : {}

  user = each.key
}
