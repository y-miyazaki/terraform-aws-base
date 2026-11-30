#--------------------------------------------------------------
# Module: aws/athena
# Purpose: Manage Athena workgroup, database, and optional CloudFront/SES named queries with on-demand table/view creation.
# Notes: Uses local-exec for DDL execution (future improvement: replace with native resources if available); tagging not yet unified.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)

  workgroup_configuration = merge(
    {
      enforce_workgroup_configuration    = true
      publish_cloudwatch_metrics_enabled = true
    },
    var.workgroup_configuration,
  )

  workgroup_result_configuration = merge(
    {},
    try(var.workgroup_configuration.result_configuration, {}),
  )

  workgroup_encryption_configuration = try(local.workgroup_result_configuration.encryption_configuration, {})

  workgroup_encryption_option = coalesce(
    try(local.workgroup_encryption_configuration.encryption_option, null),
    "SSE_S3",
  )
}

#--------------------------------------------------------------
# Provides an Athena Workgroup.
#--------------------------------------------------------------
# tfsec:ignore:aws-athena-enable-at-rest-encryption
# tfsec:ignore:aws-athena-no-encryption-override
resource "aws_athena_workgroup" "this" {
  count = var.is_enabled ? 1 : 0

  region        = local.region
  description   = var.workgroup_description
  force_destroy = false
  name          = format("%s%s", var.name_prefix, var.workgroup_name)
  state         = var.workgroup_state
  tags          = var.tags

  configuration {
    bytes_scanned_cutoff_per_query  = try(local.workgroup_configuration.bytes_scanned_cutoff_per_query, null)
    enforce_workgroup_configuration = try(local.workgroup_configuration.enforce_workgroup_configuration, true)
    dynamic "engine_version" {
      for_each = try(local.workgroup_configuration.engine_version, [])

      content {
        selected_engine_version = try(engine_version.value.selected_engine_version, null)
      }
    }
    publish_cloudwatch_metrics_enabled = try(local.workgroup_configuration.publish_cloudwatch_metrics_enabled, true)
    result_configuration {
      encryption_configuration {
        encryption_option = local.workgroup_encryption_option
        kms_key_arn       = try(local.workgroup_encryption_configuration.kms_key_arn, null)
      }
      dynamic "acl_configuration" {
        for_each = length(keys(try(local.workgroup_result_configuration.acl_configuration, {}))) == 0 ? [] : [try(local.workgroup_result_configuration.acl_configuration, {})]

        content {
          s3_acl_option = try(acl_configuration.value.s3_acl_option, null)
        }
      }
      expected_bucket_owner = try(local.workgroup_result_configuration.expected_bucket_owner, null)
      output_location       = try(local.workgroup_result_configuration.output_location, null)
    }
    requester_pays_enabled = try(local.workgroup_configuration.requester_pays_enabled, null)
  }
}

#--------------------------------------------------------------
# Provides an Athena database.
#--------------------------------------------------------------
# tfsec:ignore:aws-athena-enable-at-rest-encryption
resource "aws_athena_database" "this" {
  count = var.is_enabled ? 1 : 0

  region                = local.region
  bucket                = var.database_bucket
  comment               = var.database_comment
  expected_bucket_owner = var.database_expected_bucket_owner
  force_destroy         = false
  name                  = format("%s_%s", trimsuffix(var.name_prefix, "-"), var.database_name)
  properties            = var.database_properties

  dynamic "acl_configuration" {
    for_each = length(keys(var.database_acl_configuration)) == 0 ? [] : [var.database_acl_configuration]

    content {
      s3_acl_option = try(acl_configuration.value.s3_acl_option, "BUCKET_OWNER_FULL_CONTROL")
    }
  }
  dynamic "encryption_configuration" {
    for_each = length(keys(var.database_encryption_configuration)) == 0 ? [] : [var.database_encryption_configuration]

    content {
      encryption_option = encryption_configuration.value.encryption_option
      kms_key           = try(encryption_configuration.value.kms_key, null)
    }
  }

  depends_on = [
    aws_athena_workgroup.this
  ]
}

#--------------------------------------------------------------
# Provides an Athena Named Query resource.
# For CloudFront
#--------------------------------------------------------------
data "template_file" "cloudfront_drop_table" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  template = file("${path.module}/sql/table_drop.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.cloudfront_table_name
    log_bucket           = var.cloudfront_log_bucket
  }
}
data "template_file" "cloudfront_create_table" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  template = file("${path.module}/sql/cloudfront_table.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.cloudfront_table_name
    log_bucket           = var.cloudfront_log_bucket
  }
}

#--------------------------------------------------------------
# resource "aws_athena_named_query" "cloudfront_create_table" {
#   count       = var.is_enabled && var.enabled_cloudfront ? 1 : 0
#
#   name        = "cloudfront_table"
#   description = "Table of CloudFront."
#   workgroup   = aws_athena_workgroup.this[0].id
#   database    = aws_athena_database.this[0].name
#   query       = data.template_file.cloudfront_create_table[0].rendered
# }
#--------------------------------------------------------------
resource "null_resource" "cloudfront_create_table" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  triggers = {
    workgroup    = aws_athena_workgroup.this[0].id
    database     = aws_athena_database.this[0].id
    query_string = data.template_file.cloudfront_create_table[0].rendered
  }

  provisioner "local-exec" {
    command = <<-EOF
      aws athena start-query-execution \
        --work-group "${aws_athena_workgroup.this[0].id}" \
        --query-execution-context Database="${aws_athena_database.this[0].id}" \
        --query-string "${replace(replace(replace(data.template_file.cloudfront_drop_table[0].rendered, "`", "\\`"), "\"", "\\\""), "$", "\\$")}"
      sleep 3
      aws athena start-query-execution \
        --work-group "${aws_athena_workgroup.this[0].id}" \
        --query-execution-context Database="${aws_athena_database.this[0].id}" \
        --query-string "${replace(replace(replace(data.template_file.cloudfront_create_table[0].rendered, "`", "\\`"), "\"", "\\\""), "$", "\\$")}"
      sleep 20
    EOF
  }
}

#--------------------------------------------------------------
# Provides an Athena Named Query resource.
# For CloudFront
#--------------------------------------------------------------
data "template_file" "cloudfront_query_1week_error" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  template = file("${path.module}/sql/cloudfront_query_1week_error.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.cloudfront_table_name
    log_bucket           = var.cloudfront_log_bucket
  }
}

resource "aws_athena_named_query" "cloudfront_query_1week_error" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List errors encountered by CloudFront for a week, with no duplicate URIs.."
  name        = format("%s%s", var.name_prefix, "cloudfront-1week-error")
  query       = data.template_file.cloudfront_query_1week_error[0].rendered
  workgroup   = aws_athena_workgroup.this[0].id
}

#--------------------------------------------------------------
# Provides an Athena Named Query resource.
# For SES
#--------------------------------------------------------------
data "template_file" "ses_drop_table" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  template = file("${path.module}/sql/table_drop.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }
}
data "template_file" "ses_create_table" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  template = file("${path.module}/sql/ses_table.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }
}

resource "null_resource" "ses_create_table" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  triggers = {
    workgroup    = aws_athena_workgroup.this[0].id
    database     = aws_athena_database.this[0].id
    query_string = data.template_file.ses_create_table[0].rendered
  }
  provisioner "local-exec" {
    command = <<-EOF
      aws athena start-query-execution \
        --work-group "${aws_athena_workgroup.this[0].id}" \
        --query-execution-context Database="${aws_athena_database.this[0].id}" \
        --query-string "${replace(replace(replace(data.template_file.ses_drop_table[0].rendered, "`", "\\`"), "\"", "\\\""), "$", "\\$")}"
      sleep 3
      aws athena start-query-execution \
        --work-group "${aws_athena_workgroup.this[0].id}" \
        --query-execution-context Database="${aws_athena_database.this[0].id}" \
        --query-string "${replace(replace(replace(data.template_file.ses_create_table[0].rendered, "`", "\\`"), "\"", "\\\""), "$", "\\$")}"
      sleep 20
    EOF
  }
}
data "template_file" "ses_create_view" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  template = file("${path.module}/sql/ses_view.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.ses_table_name
  }
}

resource "null_resource" "ses_create_view" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  triggers = {
    workgroup    = aws_athena_workgroup.this[0].id
    database     = aws_athena_database.this[0].id
    query_string = data.template_file.ses_create_view[0].rendered
  }
  provisioner "local-exec" {
    command = <<-EOF
      aws athena start-query-execution \
        --work-group "${aws_athena_workgroup.this[0].id}" \
        --query-execution-context Database="${aws_athena_database.this[0].id}" \
        --query-string "${replace(replace(replace(data.template_file.ses_create_view[0].rendered, "`", "\\`"), "\"", "\\\""), "$", "\\$")}"
    EOF
  }

  depends_on = [
    null_resource.ses_create_table
  ]
}

#--------------------------------------------------------------
# Provides an Athena Named Query resource.
# For SES
#--------------------------------------------------------------
data "template_file" "ses_query_bounce_hard_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  template = file("${path.module}/sql/ses_query_bounce_hard_1week.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }
}
data "template_file" "ses_query_bounce_soft_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  template = file("${path.module}/sql/ses_query_bounce_soft_1week.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }
}

data "template_file" "ses_query_bounce_all_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  template = file("${path.module}/sql/ses_query_bounce_all_1week.sql.tpl")
  vars = {
    athena_database_name = aws_athena_database.this[0].name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }
}

resource "aws_athena_named_query" "ses_query_bounce_hard_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List hard bounces generated by SES for one week."
  name        = format("%s%s", var.name_prefix, "ses-bounce-hard-1week")
  query       = data.template_file.ses_query_bounce_hard_1week[0].rendered
  workgroup   = aws_athena_workgroup.this[0].id
}

resource "aws_athena_named_query" "ses_query_bounce_soft_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List soft bounces generated by SES for one week."
  name        = format("%s%s", var.name_prefix, "ses-bounce-soft-1week")
  query       = data.template_file.ses_query_bounce_soft_1week[0].rendered
  workgroup   = aws_athena_workgroup.this[0].id
}

resource "aws_athena_named_query" "ses_query_bounce_all_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List all bounces generated by SES for one week."
  name        = format("%s%s", var.name_prefix, "ses-bounce-all-1week")
  query       = data.template_file.ses_query_bounce_all_1week[0].rendered
  workgroup   = aws_athena_workgroup.this[0].id
}
