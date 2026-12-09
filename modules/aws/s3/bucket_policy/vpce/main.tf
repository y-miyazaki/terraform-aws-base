#--------------------------------------------------------------
# Module: aws/s3/bucket_policy/vpce
# Purpose: Attach S3 bucket policy restricting access to a specific VPC Endpoint.
# Notes: Uses Deny with StringNotEquals on aws:SourceVpce; accepts multiple VPCE IDs.
#        The Deny applies to every principal, so it can lock out administrators and AWS services (log delivery, etc.).
#        AWS service principals are exempt by default (exempt_aws_services); add admin roles to exempt_principal_arns
#        so that the bucket policy itself can still be changed from outside the VPC endpoint.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Generates an IAM policy document in JSON format for use with resources that expect policy documents such as aws_iam_policy.
#--------------------------------------------------------------
data "aws_iam_policy_document" "this" {
  version = "2012-10-17"
  statement {
    sid    = "DenyAccessOutsideSpecificVPCE"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = [
      "s3:*"
    ]
    resources = [
      "arn:aws:s3:::${var.bucket}",
      "arn:aws:s3:::${var.bucket}/*",
    ]
    condition {
      test     = "StringNotEquals"
      variable = "aws:SourceVpce"
      values   = var.vpce_ids
    }
    # Exempt AWS service principals (e.g. log delivery) so that they are not locked out
    dynamic "condition" {
      for_each = var.exempt_aws_services ? [1] : []
      content {
        test     = "BoolIfExists"
        variable = "aws:PrincipalIsAWSService"
        values   = ["false"]
      }
    }
    # Exempt break-glass principals (e.g. administrator roles) so that the policy can still be changed
    dynamic "condition" {
      for_each = length(var.exempt_principal_arns) > 0 ? [1] : []
      content {
        test     = "ArnNotLike"
        variable = "aws:PrincipalArn"
        values   = var.exempt_principal_arns
      }
    }
  }
}

#--------------------------------------------------------------
# Attaches a policy to an S3 bucket resource.
#--------------------------------------------------------------
resource "aws_s3_bucket_policy" "this" {
  count = var.attach_bucket_policy ? 1 : 0

  region = local.region
  bucket = var.bucket
  policy = data.aws_iam_policy_document.this.json
}
