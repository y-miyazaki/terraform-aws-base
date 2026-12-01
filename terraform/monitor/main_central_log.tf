#--------------------------------------------------------------
# S3 for application log
# https://registry.terraform.io/modules/terraform-aws-modules/s3-bucket/aws/latest
#--------------------------------------------------------------
# CloudFront logging requires specific ACL/canonical user configurations
# Public access blocks are intentionally configured via tfvars, not enforced here
# to allow CloudFront log delivery canonical user access
#tfsec:ignore:aws-s3-enable-versioning
#tfsec:ignore:aws-s3-block-public-policy
#tfsec:ignore:aws-s3-ignore-public-acls
#tfsec:ignore:aws-s3-no-public-buckets
#tfsec:ignore:aws-s3-block-public-acls
#tfsec:ignore:aws-s3-specify-public-access-block
module "s3_application_log" {
  source = "terraform-aws-modules/s3-bucket/aws"
  # terraform-aws-modules/s3-bucket/aws 5.18.0: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket/releases
  version = "5.18.0"

  region = var.region.primary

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
  attach_policy                             = false
  attach_public_policy                      = var.common_log.s3_application_log.attach_public_policy
  attach_require_latest_tls_policy          = true
  attach_waf_log_delivery_policy            = true
  block_public_acls                         = var.common_log.s3_application_log.block_public_acls
  block_public_policy                       = var.common_log.s3_application_log.block_public_policy
  bucket                                    = "${var.name_prefix}${var.common_log.s3_application_log.bucket}-${data.aws_caller_identity.current.account_id}"
  control_object_ownership                  = true
  create_bucket                             = var.common_log.s3_application_log.create_bucket
  force_destroy                             = var.common_log.s3_application_log.force_destroy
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
  ignore_public_acls                   = var.common_log.s3_application_log.ignore_public_acls
  lifecycle_rule                       = var.common_log.s3_application_log.lifecycle_rule
  logging                              = var.common_log.s3_application_log.logging
  object_ownership                     = "ObjectWriter"
  restrict_public_buckets              = var.common_log.s3_application_log.restrict_public_buckets
  server_side_encryption_configuration = var.common_log.s3_application_log.server_side_encryption_configuration
  tags                                 = var.tags
  versioning                           = var.common_log.s3_application_log.versioning
}

#--------------------------------------------------------------
# S3 notification for CloudFront
# https://registry.terraform.io/modules/terraform-aws-modules/s3-bucket/aws/latest/submodules/notification
#--------------------------------------------------------------
module "s3_application_log_notification_cloudfront" {
  source = "terraform-aws-modules/s3-bucket/aws//modules/notification"
  # terraform-aws-modules/s3-bucket/aws 5.18.0: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-s3-bucket/releases
  version = "5.18.0"

  region = var.region.primary

  bucket      = module.s3_application_log.s3_bucket_id
  eventbridge = true
  lambda_notifications = {
    lambda_notifications_cloudfront_logs = {
      function_arn  = module.aws_lambda_create_lambda_s3_notification_s3_object_created_for_athena.lambda_function_arn
      function_name = module.aws_lambda_create_lambda_s3_notification_s3_object_created_for_athena.lambda_function_name
      events = [
        "s3:ObjectCreated:Put",
        "s3:ObjectCreated:Post"
      ]
      source_account = data.aws_caller_identity.current.account_id
      filter_prefix  = "Logs/CloudFront"
      filter_suffix  = ".gz"
    }
  }
}
