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

  athena_database_name = try(aws_athena_database.this[0].name, "")

  # Rendered SQL (templatefile) for each query. Evaluated only when the related feature is enabled.
  cloudfront_drop_table_query = var.is_enabled && var.enabled_cloudfront ? templatefile("${path.module}/sql/table_drop.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.cloudfront_table_name
    log_bucket           = var.cloudfront_log_bucket
  }) : ""
  cloudfront_create_table_query = var.is_enabled && var.enabled_cloudfront ? templatefile("${path.module}/sql/cloudfront_table.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.cloudfront_table_name
    log_bucket           = var.cloudfront_log_bucket
  }) : ""
  cloudfront_query_1week_error_query = var.is_enabled && var.enabled_cloudfront ? templatefile("${path.module}/sql/cloudfront_query_1week_error.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.cloudfront_table_name
    log_bucket           = var.cloudfront_log_bucket
  }) : ""
  ses_drop_table_query = var.is_enabled && var.enabled_ses ? templatefile("${path.module}/sql/table_drop.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }) : ""
  ses_create_table_query = var.is_enabled && var.enabled_ses ? templatefile("${path.module}/sql/ses_table.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }) : ""
  ses_create_view_query = var.is_enabled && var.enabled_ses ? templatefile("${path.module}/sql/ses_view.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.ses_table_name
  }) : ""
  ses_query_bounce_all_1week_query = var.is_enabled && var.enabled_ses ? templatefile("${path.module}/sql/ses_query_bounce_all_1week.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }) : ""
  ses_query_bounce_hard_1week_query = var.is_enabled && var.enabled_ses ? templatefile("${path.module}/sql/ses_query_bounce_hard_1week.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }) : ""
  ses_query_bounce_soft_1week_query = var.is_enabled && var.enabled_ses ? templatefile("${path.module}/sql/ses_query_bounce_soft_1week.sql.tpl", {
    athena_database_name = local.athena_database_name
    athena_table_name    = var.ses_table_name
    log_bucket           = var.ses_log_bucket
  }) : ""

  # Shell helper used by local-exec: runs each query given as an environment variable,
  # then waits for it to reach a terminal state and fails on FAILED/CANCELLED.
  # Values are passed only via the provisioner environment (never interpolated into the shell text).
  athena_run_query_script = <<-EOT
    set -euo pipefail
    run_query() {
      local qid state i
      qid=$(aws athena start-query-execution \
        --region "$ATHENA_REGION" \
        --work-group "$ATHENA_WORKGROUP" \
        --query-execution-context "Database=$ATHENA_DATABASE" \
        --query-string "$1" \
        --query QueryExecutionId --output text)
      for i in $(seq 1 90); do
        state=$(aws athena get-query-execution \
          --region "$ATHENA_REGION" \
          --query-execution-id "$qid" \
          --query QueryExecution.Status.State --output text)
        case "$state" in
          SUCCEEDED) return 0 ;;
          FAILED | CANCELLED)
            echo "Athena query $qid finished with state $state" >&2
            return 1
            ;;
          *) sleep 2 ;;
        esac
      done
      echo "Athena query $qid did not complete in time" >&2
      return 1
    }
  EOT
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
  tags          = merge(var.tags, { Name = format("%s%s", var.name_prefix, var.workgroup_name) })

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
        kms_key_arn       = try(local.workgroup_encryption_configuration.kms_key, null)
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
    for_each = var.database_encryption_configuration.encryption_option == null ? [] : [var.database_encryption_configuration]

    content {
      encryption_option = encryption_configuration.value.encryption_option
      kms_key           = encryption_configuration.value.kms_key
    }
  }

  depends_on = [
    aws_athena_workgroup.this
  ]
}
#--------------------------------------------------------------
# Athena table/view creation (local-exec) and Named Queries.
# For CloudFront
#--------------------------------------------------------------
resource "terraform_data" "cloudfront_create_table" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  triggers_replace = {
    workgroup    = aws_athena_workgroup.this[0].id
    database     = aws_athena_database.this[0].id
    query_string = local.cloudfront_create_table_query
  }

  provisioner "local-exec" {
    command     = <<-EOF
      ${local.athena_run_query_script}
      run_query "$QUERY_DROP_TABLE"
      run_query "$QUERY_CREATE_TABLE"
    EOF
    interpreter = ["/bin/bash", "-c"]
    environment = {
      ATHENA_DATABASE    = aws_athena_database.this[0].id
      ATHENA_REGION      = local.region
      ATHENA_WORKGROUP   = aws_athena_workgroup.this[0].id
      QUERY_CREATE_TABLE = local.cloudfront_create_table_query
      QUERY_DROP_TABLE   = local.cloudfront_drop_table_query
    }
  }
}

resource "aws_athena_named_query" "cloudfront_query_1week_error" {
  count = var.is_enabled && var.enabled_cloudfront ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List errors encountered by CloudFront for a week, with no duplicate URIs.."
  name        = format("%s%s", var.name_prefix, "cloudfront-1week-error")
  query       = local.cloudfront_query_1week_error_query
  workgroup   = aws_athena_workgroup.this[0].id
}

#--------------------------------------------------------------
# For SES
#--------------------------------------------------------------
resource "terraform_data" "ses_create_table" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  triggers_replace = {
    workgroup    = aws_athena_workgroup.this[0].id
    database     = aws_athena_database.this[0].id
    query_string = local.ses_create_table_query
  }

  provisioner "local-exec" {
    command     = <<-EOF
      ${local.athena_run_query_script}
      run_query "$QUERY_DROP_TABLE"
      run_query "$QUERY_CREATE_TABLE"
    EOF
    interpreter = ["/bin/bash", "-c"]
    environment = {
      ATHENA_DATABASE    = aws_athena_database.this[0].id
      ATHENA_REGION      = local.region
      ATHENA_WORKGROUP   = aws_athena_workgroup.this[0].id
      QUERY_CREATE_TABLE = local.ses_create_table_query
      QUERY_DROP_TABLE   = local.ses_drop_table_query
    }
  }
}

resource "terraform_data" "ses_create_view" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  triggers_replace = {
    workgroup    = aws_athena_workgroup.this[0].id
    database     = aws_athena_database.this[0].id
    query_string = local.ses_create_view_query
  }

  provisioner "local-exec" {
    command     = <<-EOF
      ${local.athena_run_query_script}
      run_query "$QUERY_CREATE_VIEW"
    EOF
    interpreter = ["/bin/bash", "-c"]
    environment = {
      ATHENA_DATABASE   = aws_athena_database.this[0].id
      ATHENA_REGION     = local.region
      ATHENA_WORKGROUP  = aws_athena_workgroup.this[0].id
      QUERY_CREATE_VIEW = local.ses_create_view_query
    }
  }

  depends_on = [
    terraform_data.ses_create_table
  ]
}

resource "aws_athena_named_query" "ses_query_bounce_hard_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List hard bounces generated by SES for one week."
  name        = format("%s%s", var.name_prefix, "ses-bounce-hard-1week")
  query       = local.ses_query_bounce_hard_1week_query
  workgroup   = aws_athena_workgroup.this[0].id
}

resource "aws_athena_named_query" "ses_query_bounce_soft_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List soft bounces generated by SES for one week."
  name        = format("%s%s", var.name_prefix, "ses-bounce-soft-1week")
  query       = local.ses_query_bounce_soft_1week_query
  workgroup   = aws_athena_workgroup.this[0].id
}

resource "aws_athena_named_query" "ses_query_bounce_all_1week" {
  count = var.is_enabled && var.enabled_ses ? 1 : 0

  region      = local.region
  database    = aws_athena_database.this[0].name
  description = "List all bounces generated by SES for one week."
  name        = format("%s%s", var.name_prefix, "ses-bounce-all-1week")
  query       = local.ses_query_bounce_all_1week_query
  workgroup   = aws_athena_workgroup.this[0].id
}
