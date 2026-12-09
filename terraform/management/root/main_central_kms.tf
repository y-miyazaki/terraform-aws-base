#--------------------------------------------------------------
# KMS Customer Master Key using terraform-aws-modules/kms/aws
#--------------------------------------------------------------
module "kms_key" {
  for_each = var.kms

  source = "terraform-aws-modules/kms/aws"
  # terraform-aws-modules/kms/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-kms/releases
  version = "4.2.2"

  create = each.value.is_enabled
  region = var.region.primary

  aliases                 = ["${var.name_prefix}${each.key}"]
  deletion_window_in_days = each.value.deletion_window_in_days
  description             = each.value.description
  enable_default_policy   = true
  enable_key_rotation     = true
  #   key_owners              = var.key_owners
  #   key_administrators      = var.key_administrators
  key_statements = [
    {
      sid = "AllowServices"
      principals = [{
        type = "Service"
        identifiers = [
          "aiops.amazonaws.com",
          "cloudwatch.amazonaws.com",
          "events.amazonaws.com",
          "logs.${var.region.primary}.amazonaws.com",
          "ses.amazonaws.com",
          "sns.amazonaws.com",
        ]
      }]
      actions = [
        "kms:Encrypt",
        "kms:Decrypt",
        "kms:GenerateDataKey*",
        "kms:GetKeyPolicy",
        "kms:ReEncrypt*",
        "kms:DescribeKey",
      ]
      resources = ["arn:aws:kms:${var.region.primary}:${data.aws_caller_identity.current.account_id}:key/*"]
      conditions = [
        {
          test     = "StringEquals"
          variable = "aws:SourceAccount"
          values   = [data.aws_caller_identity.current.account_id]
        }
      ]
    },
    {
      # Required when a Step Functions state machine encrypted with this key has CloudWatch Logs integration enabled.
      # https://docs.aws.amazon.com/step-functions/latest/dg/encryption-at-rest.html
      sid = "AllowLogDeliveryForStepFunctions"
      principals = [{
        type        = "Service"
        identifiers = ["delivery.logs.amazonaws.com"]
      }]
      actions   = ["kms:Decrypt"]
      resources = ["*"]
      conditions = [
        {
          test     = "StringEquals"
          variable = "aws:SourceAccount"
          values   = [data.aws_caller_identity.current.account_id]
        }
      ]
    },
  ]

  tags = merge(var.tags, {
    Name = "${var.name_prefix}${each.key}"
  })
}
