#--------------------------------------------------------------
# For CloudTrail
#--------------------------------------------------------------
#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  aws_sns_topic_cloudtrail = merge(var.security_cloudtrail.aws_sns_topic, {
    name = "${var.name_prefix}${var.security_cloudtrail.aws_sns_topic.name}"
    }
  )
  aws_sns_topic_subscription_cloudtrail = merge(var.security_cloudtrail.aws_sns_topic_subscription, {
    endpoint = module.lambda_function_cloudtrail.lambda_function_arn
    }
  )
  aws_iam_role_cloudtrail = merge(var.security_cloudtrail.aws_iam_role, {
    name = "${var.name_prefix}${var.security_cloudtrail.aws_iam_role.name}"
    }
  )
  aws_iam_policy_cloudtrail = merge(var.security_cloudtrail.aws_iam_policy, {
    name = "${var.name_prefix}${var.security_cloudtrail.aws_iam_policy.name}"
    }
  )
  #   aws_s3_bucket_cloudtrail = merge(var.security_cloudtrail.aws_s3_bucket, {
  #     bucket = "${var.name_prefix}${var.security_cloudtrail.aws_s3_bucket.bucket}-${data.aws_caller_identity.current.account_id}"
  #     logging = [
  #       {
  #         target_bucket = module.aws_s3_bucket_log_cloudtrail.id
  #         target_prefix = "CloudTrail/"
  #       }
  #     ]
  #     }
  #   )
  aws_cloudtrail_cloudtrail = merge(var.security_cloudtrail.aws_cloudtrail, {
    name = "${var.name_prefix}${var.security_cloudtrail.aws_cloudtrail.name}"
    }
  )
}

#--------------------------------------------------------------
# Provides a CloudTrail.
#--------------------------------------------------------------
module "aws_security_cloudtrail" {
  source = "../../modules/aws/security/cloudtrail/cloudtrail"

  is_enabled = var.security_cloudtrail.is_enabled && !local.control_tower_managed_services.cloudtrail
  region     = var.region.global

  account_id     = data.aws_caller_identity.current.account_id
  aws_cloudtrail = local.aws_cloudtrail_cloudtrail
  aws_cloudwatch_log_group = {
    name              = "${var.name_prefix}aws-cloudtrail-logs"
    kms_key_id        = module.kms_key[var.region.global].key_arn
    retention_in_days = coalesce(try(var.cloudwatch_log_group.override.security_cloudtrail.retention_in_days, null), var.cloudwatch_log_group.retention_in_days)
  }
  aws_iam_policy = local.aws_iam_policy_cloudtrail
  aws_iam_role   = local.aws_iam_role_cloudtrail
  aws_s3_bucket_existing = {
    # The S3 bucket id
    bucket_id = module.s3_cloudtrail.s3_bucket_id
    # The S3 bucket arn
    bucket_arn = module.s3_cloudtrail.s3_bucket_arn
  }
  aws_sns_topic                 = local.aws_sns_topic_cloudtrail
  aws_sns_topic_subscription    = local.aws_sns_topic_subscription_cloudtrail
  cloudtrail_kms_master_key_id  = module.kms_key[var.region.global].key_id
  cloudwatch_2_event_exclusions = var.security_cloudtrail.cloudwatch_2_event_exclusions
  cloudwatch_4_event_exclusions = var.security_cloudtrail.cloudwatch_4_event_exclusions
  cloudwatch_name_prefix        = var.name_prefix
  is_s3_enabled                 = var.security_cloudtrail.is_s3_enabled
  sns_kms_master_key_id         = module.kms_key[var.region.global].key_id

  tags = var.tags
  depends_on = [
    module.s3_cloudtrail,
  ]
}

#--------------------------------------------------------------
# Provides a CloudWatch Log Metric Filter And Alarm resource.
#--------------------------------------------------------------
module "aws_cloudwatch_alarm_cloudtrail" {
  source = "../../modules/aws/cloudwatch/alarm/log"

  is_enabled = var.security_cloudtrail.is_enabled && !local.control_tower_managed_services.cloudtrail
  region     = var.region.global

  alarm_actions                     = var.security_cloudtrail.is_enabled && !local.control_tower_managed_services.cloudtrail ? [module.aws_security_cloudtrail.sns_topic_arn] : []
  auto_log_group_names_exclude_list = []
  auto_log_group_names_include_list = []
  aws_cloudwatch_log_metric_filter  = var.security_cloudtrail.aws_cloudwatch_log_metric_filter
  aws_cloudwatch_metric_alarm       = var.security_cloudtrail.aws_cloudwatch_metric_alarm
  create_auto_log_group_names       = false
  log_group_names                   = var.security_cloudtrail.is_enabled && !local.control_tower_managed_services.cloudtrail ? [module.aws_security_cloudtrail.log_group_name] : []
  name_prefix                       = var.name_prefix
  ok_actions                        = var.security_cloudtrail.is_enabled && !local.control_tower_managed_services.cloudtrail ? [module.aws_security_cloudtrail.sns_topic_arn] : []

  tags = var.tags
}

#--------------------------------------------------------------
# Create Lambda function
# https://registry.terraform.io/modules/terraform-aws-modules/lambda/aws/latest
#--------------------------------------------------------------
# tfsec:ignore:aws-lambda-enable-tracing
module "lambda_function_cloudtrail" {
  source = "terraform-aws-modules/lambda/aws"
  # terraform-aws-modules/lambda/aws 8.13.2: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-lambda/releases
  version = "8.13.3"

  create = var.security_cloudtrail.is_enabled && !local.control_tower_managed_services.cloudtrail
  region = var.region.global

  allowed_triggers = {
    trigger = {
      action              = "lambda:InvokeFunction"
      event_source_token  = null
      principal           = "sns.amazonaws.com"
      qualifier           = null
      source_account      = null
      source_arn          = module.aws_security_cloudtrail.sns_topic_arn
      statement_id        = "CloudTrailDetection"
      statement_id_prefix = null
    }
  }
  architectures                     = ["arm64"]
  attach_network_policy             = var.common_lambda.vpc.is_enabled
  cloudwatch_logs_kms_key_id        = module.kms_key[var.region.global].key_arn
  cloudwatch_logs_retention_in_days = coalesce(try(var.cloudwatch_log_group.override.security_cloudtrail.retention_in_days, null), var.cloudwatch_log_group.retention_in_days)
  # create_async_event_config is set on every Lambda by policy; it only takes effect for asynchronous invocations.
  create_async_event_config                   = true
  create_current_version_allowed_triggers     = false
  create_package                              = false
  create_role                                 = false
  create_unqualified_alias_async_event_config = false
  description                                 = "This program sends the result of CloudTrail to Slack."
  environment_variables = {
    LOGGER_FORMATTER = "json"
    LOGGER_OUT       = "stdout"
    LOGGER_LEVEL     = "warn"
    # Override SLACK_* with priority: override > defaults
    SLACK_OAUTH_ACCESS_TOKEN = coalesce(try(var.slack.override.security_cloudtrail.oauth_access_token, null), var.slack.oauth_access_token)
    SLACK_CHANNEL_ID         = coalesce(try(var.slack.override.security_cloudtrail.channel_id, null), var.slack.channel_id)
  }
  function_name                 = "${var.name_prefix}cloudwatch-alarm-cloudtrail-to-sns-to-slack"
  handler                       = "cloudwatch_alarm_to_sns_to_slack"
  lambda_role                   = module.aws_iam_role_lambda.arn
  layers                        = []
  local_existing_package        = "../../lambda/outputs/go_cloudwatch_alarm_to_sns_to_slack.zip"
  logging_application_log_level = "WARN"
  logging_log_format            = "JSON"
  logging_system_log_level      = "WARN"
  # NOTE: destination_on_failure / dead_letter_target_arn are intentionally omitted for now (no consumer or alarm exists yet).
  # Failed async invocations are retried per the values below (service defaults) and then dropped. Add a DLQ or on-failure destination with an alarm to enable.
  maximum_event_age_in_seconds = 21600
  maximum_retry_attempts       = 2
  memory_size                  = 128
  publish                      = false
  # provided.al2023 (OS-only runtime): Lambda deprecation date 2029-06-30 (block create 2029-07-31 / block update 2029-08-31).
  # Check before upgrading: https://docs.aws.amazon.com/lambda/latest/dg/lambda-runtimes.html#runtimes-supported
  runtime                = "provided.al2023"
  tags                   = var.tags
  timeout                = 300
  tracing_mode           = "PassThrough"
  vpc_security_group_ids = var.common_lambda.vpc.is_enabled ? var.common_lambda.vpc.create_vpc ? [module.lambda_vpc.default_security_group_id] : [var.common_lambda.vpc.exists.security_group_id] : []
  vpc_subnet_ids         = var.common_lambda.vpc.is_enabled ? var.common_lambda.vpc.create_vpc ? module.lambda_vpc.private_subnets : var.common_lambda.vpc.exists.private_subnets : []

  depends_on = [
    module.lambda_vpc
  ]
}
