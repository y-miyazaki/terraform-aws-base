#--------------------------------------------------------------
# Module: aws/security/config/rule/s3
# Purpose: AWS Config managed rules and remediation configurations enforcing S3 security posture (public access blocks, encryption, SSL-only, versioning) and CloudTrail data events.
# Notes: Multiple remediation configurations leverage SSM Automation runbooks; future enhancement: parameterize rule selection and remediation toggles; verify description accuracy for versioning rule text.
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
resource "aws_config_config_rule" "cloudtrail_s3_dataevents_enabled" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks whether at least one AWS CloudTrail trail is logging Amazon S3 data events for all S3 buckets. The rule is NON_COMPLIANT if trails log data events for S3 buckets is not configured."
  name        = "${local.name_prefix}cloudtrail-s3-dataevents-enabled"
  tags        = merge(var.tags, { Name = "${local.name_prefix}cloudtrail-s3-dataevents-enabled" })

  source {
    owner             = "AWS"
    source_identifier = "CLOUDTRAIL_S3_DATAEVENTS_ENABLED"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_account_level_public_access_blocks" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks whether the required public access block settings are configured from account level. The rule is NON_COMPLIANT when the public access block settings are not configured from account level."
  name        = "${local.name_prefix}s3-account-level-public-access-blocks"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-account-level-public-access-blocks" })

  source {
    owner             = "AWS"
    source_identifier = "S3_ACCOUNT_LEVEL_PUBLIC_ACCESS_BLOCKS"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_account_level_public_access_blocks" {
  count = var.is_enabled && var.is_configure_s3_bucket_public_access_block ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_account_level_public_access_blocks[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-block-public-s3.html
  target_id   = "AWSConfigRemediation-ConfigureS3PublicAccessBlock"
  target_type = "SSM_DOCUMENT"

  parameter {
    name           = "AccountId"
    resource_value = "RESOURCE_ID"
  }
  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name         = "BlockPublicAcls"
    static_value = var.configure_s3_bucket_public_access_block.block_public_acls
  }
  parameter {
    name         = "BlockPublicPolicy"
    static_value = var.configure_s3_bucket_public_access_block.block_public_policy
  }
  parameter {
    name         = "IgnorePublicAcls"
    static_value = var.configure_s3_bucket_public_access_block.ignore_public_acls
  }
  parameter {
    name         = "RestrictPublicBuckets"
    static_value = var.configure_s3_bucket_public_access_block.restrict_public_buckets
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-bucket-blacklisted-actions-prohibited" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-bucket-blacklisted-actions-prohibited"
#   description = "Checks that the S3 bucket policy does not allow blacklisted bucket-level and object-level actions for principals from other AWS Accounts. The rule is non-compliant if any blacklisted actions are allowed by the S3 bucket policy."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_BUCKET_BLACKLISTED_ACTIONS_PROHIBITED"
#   }
#   tags = var.tags
# }

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-bucket-default-lock-enabled" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-bucket-default-lock-enabled"
#   description = "Checks whether Amazon S3 bucket has lock enabled, by default. The rule is NON_COMPLIANT if the lock is not enabled."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_BUCKET_DEFAULT_LOCK_ENABLED"
#   }
#   tags = var.tags
# }

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_bucket_level_public_access_prohibited" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks if Amazon Simple Storage Service (Amazon S3) buckets are publicly accessible. This rule is NON_COMPLIANT if an Amazon S3 bucket is not listed in the excludedPublicBuckets parameter and bucket level settings are public."
  name        = "${local.name_prefix}s3-bucket-level-public-access-prohibited"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-bucket-level-public-access-prohibited" })

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_LEVEL_PUBLIC_ACCESS_PROHIBITED"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_bucket_level_public_access_prohibited" {
  count = var.is_enabled && var.is_configure_s3_bucket_public_access_block ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_bucket_level_public_access_prohibited[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-block-public-s3-bucket.html
  target_id   = "AWSConfigRemediation-ConfigureS3BucketPublicAccessBlock"
  target_type = "SSM_DOCUMENT"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name         = "BlockPublicAcls"
    static_value = var.configure_s3_bucket_public_access_block.block_public_acls
  }
  parameter {
    name         = "BlockPublicPolicy"
    static_value = var.configure_s3_bucket_public_access_block.block_public_policy
  }
  parameter {
    name           = "BucketName"
    resource_value = "RESOURCE_ID"
  }
  parameter {
    name         = "IgnorePublicAcls"
    static_value = var.configure_s3_bucket_public_access_block.ignore_public_acls
  }
  parameter {
    name         = "RestrictPublicBuckets"
    static_value = var.configure_s3_bucket_public_access_block.restrict_public_buckets
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-bucket-logging-enabled" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-bucket-logging-enabled"
#   description = "Checks whether logging is enabled for your S3 buckets."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_BUCKET_LOGGING_ENABLED"
#   }
#   tags = var.tags
# }

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-bucket-policy-grantee-check" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-bucket-policy-grantee-check"
#   description = "Checks that the access granted by the Amazon S3 bucket is restricted to any of the AWS principals, federated users, service principals, IP addresses, or VPCs that you provide. The rule is COMPLIANT if a bucket policy is not present."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_BUCKET_POLICY_GRANTEE_CHECK"
#   }
#   tags = var.tags
# }

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-bucket-policy-not-more-permissive" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-bucket-policy-not-more-permissive"
#   description = "Verifies that your Amazon S3 bucket policies do not allow other inter-account permissions than the control S3 bucket policy that you provide."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_BUCKET_POLICY_NOT_MORE_PERMISSIVE"
#   }
#   tags = var.tags
# }

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_bucket_public_read_prohibited" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks that your Amazon S3 buckets do not allow public read access. The rule checks the Block Public Access settings, the bucket policy, and the bucket access control list (ACL)."
  name        = "${local.name_prefix}s3-bucket-public-read-prohibited"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-bucket-public-read-prohibited" })

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_PUBLIC_READ_PROHIBITED"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_bucket_public_read_prohibited" {
  count = var.is_enabled && var.is_disable_s3_bucket_public_read_write ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_bucket_public_read_prohibited[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-disables3bucketpublicreadwrite.html
  target_id   = "AWS-DisableS3BucketPublicReadWrite"
  target_type = "SSM_DOCUMENT"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name           = "S3BucketName"
    resource_value = "RESOURCE_ID"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_bucket_public_write_prohibited" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks that your Amazon S3 buckets do not allow public write access. The rule checks the Block Public Access settings, the bucket policy, and the bucket access control list (ACL)."
  name        = "${local.name_prefix}s3-bucket-public-write-prohibited"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-bucket-public-write-prohibited" })

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_PUBLIC_WRITE_PROHIBITED"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_bucket_public_write_prohibited" {
  count = var.is_enabled && var.is_disable_s3_bucket_public_read_write ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_bucket_public_write_prohibited[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-disables3bucketpublicreadwrite.html
  target_id   = "AWS-DisableS3BucketPublicReadWrite"
  target_type = "SSM_DOCUMENT"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name           = "S3BucketName"
    resource_value = "RESOURCE_ID"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-bucket-replication-enabled" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-bucket-replication-enabled"
#   description = "Checks whether the Amazon S3 buckets have cross-region replication enabled."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_BUCKET_REPLICATION_ENABLED"
#   }
#   tags = var.tags
# }

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_bucket_server_side_encryption_enabled" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks that your Amazon S3 bucket either has S3 default encryption enabled or that the S3 bucket policy explicitly denies put-object requests without server side encryption."
  name        = "${local.name_prefix}s3-bucket-server-side-encryption-enabled"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-bucket-server-side-encryption-enabled" })

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_SERVER_SIDE_ENCRYPTION_ENABLED"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_bucket_server_side_encryption_enabled" {
  count = var.is_enabled && var.is_enabled_s3_bucket_encryption ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_bucket_server_side_encryption_enabled[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-enableS3bucketencryption.html
  target_id   = "AWS-EnableS3BucketEncryption"
  target_type = "SSM_DOCUMENT"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name           = "BucketName"
    resource_value = "RESOURCE_ID"
  }
  parameter {
    name         = "SSEAlgorithm"
    static_value = var.enabled_s3_bucket_encryption_sse_algorithm
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
# SecurityHub: enabled
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_bucket_ssl_requests_only" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks whether S3 buckets have policies that require requests to use Secure Socket Layer (SSL)."
  name        = "${local.name_prefix}s3-bucket-ssl-requests-only"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-bucket-ssl-requests-only" })

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_SSL_REQUESTS_ONLY"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_bucket_ssl_requests_only" {
  count = var.is_enabled && var.is_restrict_bucket_ssl_requests_only ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_bucket_ssl_requests_only[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-s3-deny-http.html
  target_id   = "AWSConfigRemediation-RestrictBucketSSLRequestsOnly"
  target_type = "SSM_DOCUMENT"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name           = "BucketName"
    resource_value = "RESOURCE_ID"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
resource "aws_config_config_rule" "s3_bucket_versioning_enabled" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  description = "Checks that none of the specified applications are installed on the instance. Optionally, specify the version. Newer versions will not be blacklisted. Optionally, specify the platform to apply the rule only to instances running that platform."
  name        = "${local.name_prefix}s3-bucket-versioning-enabled"
  tags        = merge(var.tags, { Name = "${local.name_prefix}s3-bucket-versioning-enabled" })

  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_VERSIONING_ENABLED"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Remediation Configuration.
#--------------------------------------------------------------
resource "aws_config_remediation_configuration" "s3_bucket_versioning_enabled" {
  count = var.is_enabled && var.is_configure_s3_bucket_versioning ? 1 : 0

  region                     = local.region
  automatic                  = true
  config_rule_name           = aws_config_config_rule.s3_bucket_versioning_enabled[0].name
  maximum_automatic_attempts = 5
  retry_attempt_seconds      = 60
  # https://docs.aws.amazon.com/systems-manager-automation-runbooks/latest/userguide/automation-aws-configures3bucketversioning.html
  target_id   = "AWS-ConfigureS3BucketVersioning"
  target_type = "SSM_DOCUMENT"

  parameter {
    name         = "AutomationAssumeRole"
    static_value = var.ssm_automation_assume_role_arn
  }
  parameter {
    name           = "BucketName"
    resource_value = "RESOURCE_ID"
  }
  parameter {
    name         = "VersioningState"
    static_value = "Enabled"
  }
}

#--------------------------------------------------------------
# Provides an AWS Config Rule.
#--------------------------------------------------------------
# resource "aws_config_config_rule" "s3-default-encryption-kms" {
#   count       = var.is_enabled ? 1 : 0
#
#   region      = local.region
#   name        = "${local.name_prefix}s3-default-encryption-kms"
#   description = "Checks whether the Amazon S3 buckets are encrypted with AWS Key Management Service(AWS KMS). The rule is NON_COMPLIANT if the Amazon S3 bucket is not encrypted with AWS KMS key."
#   source {
#     owner             = "AWS"
#     source_identifier = "S3_DEFAULT_ENCRYPTION_KMS"
#   }
#   tags = var.tags
# }
