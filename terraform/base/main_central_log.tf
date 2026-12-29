#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  s3_log_bucket        = "${var.name_prefix}${var.common_log.s3_log.bucket}-${data.aws_caller_identity.current.account_id}"
  s3_cloudtrail_bucket = "${var.name_prefix}${var.common_log.s3_cloudtrail.bucket}-${data.aws_caller_identity.current.account_id}"
  config_role_names = local.is_enabled_security_config ? [
    for region in var.region.targets : module.aws_security_config_create[region].config_role_name
  ] : []
}

#--------------------------------------------------------------
# S3 for log.
# https://registry.terraform.io/modules/terraform-aws-modules/s3-bucket/aws/latest
#--------------------------------------------------------------
module "s3_log" {
  source = "terraform-aws-modules/s3-bucket/aws"
  # terraform-aws-modules/s3-bucket/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket/releases
  version = "5.18.0"

  region = var.region.primary

  # Accept S3 server access logs only from this account (without it any account can deliver logs into the bucket).
  access_log_delivery_policy_source_accounts = [data.aws_caller_identity.current.account_id]

  attach_access_log_delivery_policy         = true
  attach_analytics_destination_policy       = false
  attach_cloudtrail_log_delivery_policy     = true
  attach_deny_incorrect_encryption_headers  = false
  attach_deny_incorrect_kms_key_sse         = false
  attach_deny_insecure_transport_policy     = true
  attach_deny_ssec_encrypted_object_uploads = false
  attach_deny_unencrypted_object_uploads    = false
  attach_elb_log_delivery_policy            = true
  attach_inventory_destination_policy       = false
  attach_lb_log_delivery_policy             = true
  attach_policy                             = true
  attach_public_policy                      = var.common_log.s3_log.attach_public_policy
  attach_require_latest_tls_policy          = true
  attach_waf_log_delivery_policy            = true
  block_public_acls                         = var.common_log.s3_log.block_public_acls
  block_public_policy                       = var.common_log.s3_log.block_public_policy
  bucket                                    = local.s3_log_bucket
  control_object_ownership                  = true
  create_bucket                             = var.common_log.s3_log.create_bucket
  force_destroy                             = var.common_log.s3_log.force_destroy
  grant = [
    {
      type       = "CanonicalUser"
      permission = "FULL_CONTROL"
      id         = data.aws_canonical_user_id.current.id
    },
    {
      type       = "CanonicalUser"
      permission = "FULL_CONTROL"
      id         = data.aws_cloudfront_log_delivery_canonical_user_id.current.id
      # Ref. https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/AccessLogs.html
    },
  ]
  ignore_public_acls                   = var.common_log.s3_log.ignore_public_acls
  lifecycle_rule                       = var.common_log.s3_log.lifecycle_rule
  logging                              = null
  object_ownership                     = "ObjectWriter"
  policy                               = data.aws_iam_policy_document.s3_log_combined.json
  restrict_public_buckets              = var.common_log.s3_log.restrict_public_buckets
  server_side_encryption_configuration = var.common_log.s3_log.server_side_encryption_configuration
  tags                                 = var.tags
  versioning                           = var.common_log.s3_log.versioning
  website                              = {}
}

#--------------------------------------------------------------
# Provides a S3 bucket policy for Config.
# Policy for log.
#--------------------------------------------------------------
module "aws_s3_policy_config_log" {
  source = "../../modules/aws/s3/bucket_policy/config"

  region = var.region.primary

  account_id           = data.aws_caller_identity.current.account_id
  attach_bucket_policy = false
  bucket               = local.s3_log_bucket
  config_role_names    = local.config_role_names
}

#--------------------------------------------------------------
# Provides a S3 bucket policy for Redshift.
# Policy for log.
#--------------------------------------------------------------
module "aws_s3_policy_redshift_log" {
  source = "../../modules/aws/s3/bucket_policy/redshift"

  region = var.region.primary

  attach_bucket_policy = false
  bucket               = local.s3_log_bucket
}

#--------------------------------------------------------------
# Combined bucket policy for the log bucket (AWS Config and Redshift statements).
#--------------------------------------------------------------
data "aws_iam_policy_document" "s3_log_combined" {
  source_policy_documents = compact([
    module.aws_s3_policy_config_log.policy_json,
    module.aws_s3_policy_redshift_log.policy_json,
  ])
}

#--------------------------------------------------------------
# S3 for cloudtrail.
# https://registry.terraform.io/modules/terraform-aws-modules/s3-bucket/aws/latest
#--------------------------------------------------------------
module "s3_cloudtrail" {
  source = "terraform-aws-modules/s3-bucket/aws"
  # terraform-aws-modules/s3-bucket/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket/releases
  version = "5.18.0"

  region = var.region.primary

  attach_access_log_delivery_policy         = false
  attach_analytics_destination_policy       = false
  attach_cloudtrail_log_delivery_policy     = true
  attach_deny_incorrect_encryption_headers  = false
  attach_deny_incorrect_kms_key_sse         = false
  attach_deny_insecure_transport_policy     = true
  attach_deny_ssec_encrypted_object_uploads = false
  attach_deny_unencrypted_object_uploads    = false
  attach_elb_log_delivery_policy            = false
  attach_inventory_destination_policy       = false
  attach_lb_log_delivery_policy             = false
  attach_policy                             = false
  attach_public_policy                      = var.common_log.s3_cloudtrail.attach_public_policy
  attach_require_latest_tls_policy          = true
  attach_waf_log_delivery_policy            = false
  block_public_acls                         = var.common_log.s3_cloudtrail.block_public_acls
  block_public_policy                       = var.common_log.s3_cloudtrail.block_public_policy
  bucket                                    = local.s3_cloudtrail_bucket
  control_object_ownership                  = true
  create_bucket                             = var.common_log.s3_cloudtrail.create_bucket && !local.control_tower_managed_services.cloudtrail
  force_destroy                             = var.common_log.s3_cloudtrail.force_destroy
  ignore_public_acls                        = var.common_log.s3_cloudtrail.ignore_public_acls
  lifecycle_rule                            = var.common_log.s3_cloudtrail.lifecycle_rule
  logging = {
    target_bucket = module.s3_log.s3_bucket_id
    target_prefix = "AccessLogs/${data.aws_caller_identity.current.account_id}/S3/${local.s3_cloudtrail_bucket}/"
  }
  object_ownership                     = "BucketOwnerEnforced"
  restrict_public_buckets              = var.common_log.s3_cloudtrail.restrict_public_buckets
  server_side_encryption_configuration = var.common_log.s3_cloudtrail.server_side_encryption_configuration
  tags                                 = var.tags
  versioning                           = var.common_log.s3_cloudtrail.versioning
  website                              = {}
}
