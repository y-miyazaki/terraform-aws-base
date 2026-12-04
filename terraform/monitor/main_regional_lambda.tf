#--------------------------------------------------------------
# Alarm notification pipeline (CloudWatch Alarm -> SNS -> Lambda -> Slack).
# Deployed to each monitor region (local.monitor_regions: primary, global when it differs, other region.targets).
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides a SNS
# For Metric
#--------------------------------------------------------------
module "aws_sns_subscription_lambda_metric" {
  for_each = local.monitor_regions

  source = "../../modules/aws/sns/subscription"

  region = each.value

  aws_sns_topic = merge(var.common_lambda.metric.aws_sns_topic, {
    name = "${var.name_prefix}${var.common_lambda.metric.aws_sns_topic.name}"
    }
  )
  aws_sns_topic_subscription = {
    protocol                        = var.common_lambda.aws_sns_topic_subscription.protocol
    endpoint                        = module.aws_lambda_create_lambda_metric[each.key].lambda_function_arn
    endpoint_auto_confirms          = var.common_lambda.aws_sns_topic_subscription.endpoint_auto_confirms
    confirmation_timeout_in_minutes = var.common_lambda.aws_sns_topic_subscription.confirmation_timeout_in_minutes
    raw_message_delivery            = var.common_lambda.aws_sns_topic_subscription.raw_message_delivery
    filter_policy                   = var.common_lambda.aws_sns_topic_subscription.filter_policy
    delivery_policy                 = var.common_lambda.aws_sns_topic_subscription.delivery_policy
    redrive_policy                  = var.common_lambda.aws_sns_topic_subscription.redrive_policy
  }
  kms_master_key_id = module.kms_key[each.key].key_id

  tags = var.tags
}

#--------------------------------------------------------------
# Create Lambda function
# For Metric
# https://registry.terraform.io/modules/terraform-aws-modules/lambda/aws/latest
#--------------------------------------------------------------
module "aws_lambda_create_lambda_metric" {
  for_each = local.monitor_regions

  source = "terraform-aws-modules/lambda/aws"
  # terraform-aws-modules/lambda/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-lambda/releases
  version = "8.13.3"

  region = each.value

  allowed_triggers = {
    trigger = {
      action              = "lambda:InvokeFunction"
      event_source_token  = null
      principal           = "sns.amazonaws.com"
      qualifier           = null
      source_account      = null
      source_arn          = "arn:aws:sns:${each.value}:${data.aws_caller_identity.current.account_id}:${var.name_prefix}${var.common_lambda.metric.aws_sns_topic.name}"
      statement_id        = "MetricDetection"
      statement_id_prefix = null
    }
  }
  architectures                     = ["arm64"]
  attach_network_policy             = var.common_lambda.vpc.is_enabled
  cloudwatch_logs_kms_key_id        = module.kms_key[each.key].key_arn
  cloudwatch_logs_retention_in_days = coalesce(try(var.cloudwatch_log_group.override.common_lambda_metric.retention_in_days, null), var.cloudwatch_log_group.retention_in_days)
  # create_async_event_config is set on every Lambda by policy; it only takes effect for asynchronous invocations.
  create_async_event_config                   = true
  create_current_version_allowed_triggers     = false
  create_package                              = false
  create_role                                 = false
  create_unqualified_alias_async_event_config = false
  description                                 = "This program sends the result of metric to Slack."
  environment_variables = merge({
    LOGGER_FORMATTER    = "json"
    LOGGER_OUT          = "stdout"
    LOGGER_LEVEL        = "warn"
    DYNAMODB_TABLE_NAME = module.dynamodb_table_monitor_log[each.key].dynamodb_table_id
    # Override SLACK_* with priority: override > defaults
    SLACK_OAUTH_ACCESS_TOKEN = coalesce(try(var.slack.override.common_lambda_metric.oauth_access_token, null), local.slack_oauth_access_token)
    SLACK_CHANNEL_ID         = coalesce(try(var.slack.override.common_lambda_metric.channel_id, null), var.slack.channel_id)
  }, local.devops_agent_webhook_locale_environment, local.devops_agent_webhook_hmac_secret_environment, var.common_lambda.metric.aws_lambda_function.environment)
  function_name                 = "${var.name_prefix}cloudwatch-alarm-metric-to-sns-to-slack"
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
  vpc_security_group_ids = local.lambda_vpc_security_group_ids[each.key]
  vpc_subnet_ids         = local.lambda_vpc_subnet_ids[each.key]
}

#--------------------------------------------------------------
# Provides a SNS
# For Log
#--------------------------------------------------------------
module "aws_sns_subscription_lambda_log" {
  for_each = local.monitor_regions

  source = "../../modules/aws/sns/subscription"

  region = each.value

  aws_sns_topic = merge(var.common_lambda.log.aws_sns_topic, {
    name = "${var.name_prefix}${var.common_lambda.log.aws_sns_topic.name}"
    }
  )
  aws_sns_topic_subscription = {
    protocol                        = var.common_lambda.aws_sns_topic_subscription.protocol
    endpoint                        = module.aws_lambda_create_lambda_log[each.key].lambda_function_arn
    endpoint_auto_confirms          = var.common_lambda.aws_sns_topic_subscription.endpoint_auto_confirms
    confirmation_timeout_in_minutes = var.common_lambda.aws_sns_topic_subscription.confirmation_timeout_in_minutes
    raw_message_delivery            = var.common_lambda.aws_sns_topic_subscription.raw_message_delivery
    filter_policy                   = var.common_lambda.aws_sns_topic_subscription.filter_policy
    delivery_policy                 = var.common_lambda.aws_sns_topic_subscription.delivery_policy
    redrive_policy                  = var.common_lambda.aws_sns_topic_subscription.redrive_policy
  }
  kms_master_key_id = module.kms_key[each.key].key_id

  tags = var.tags
}

#--------------------------------------------------------------
# Create Lambda function
# For Log
# https://registry.terraform.io/modules/terraform-aws-modules/lambda/aws/latest
#--------------------------------------------------------------
module "aws_lambda_create_lambda_log" {
  for_each = local.monitor_regions

  source = "terraform-aws-modules/lambda/aws"
  # terraform-aws-modules/lambda/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-lambda/releases
  version = "8.13.3"

  region = each.value

  allowed_triggers = {
    trigger = {
      action              = "lambda:InvokeFunction"
      event_source_token  = null
      principal           = "sns.amazonaws.com"
      qualifier           = null
      source_account      = null
      source_arn          = "arn:aws:sns:${each.value}:${data.aws_caller_identity.current.account_id}:${var.name_prefix}${var.common_lambda.log.aws_sns_topic.name}"
      statement_id        = "LogDetection"
      statement_id_prefix = null
    }
  }
  architectures                     = ["arm64"]
  attach_network_policy             = var.common_lambda.vpc.is_enabled
  cloudwatch_logs_kms_key_id        = module.kms_key[each.key].key_arn
  cloudwatch_logs_retention_in_days = coalesce(try(var.cloudwatch_log_group.override.common_lambda_log.retention_in_days, null), var.cloudwatch_log_group.retention_in_days)
  # create_async_event_config is set on every Lambda by policy; it only takes effect for asynchronous invocations.
  create_async_event_config                   = true
  create_current_version_allowed_triggers     = false
  create_package                              = false
  create_role                                 = false
  create_unqualified_alias_async_event_config = false
  description                                 = "This program sends the result of log to Slack."
  environment_variables = merge({
    LOGGER_FORMATTER = "json"
    LOGGER_OUT       = "stdout"
    LOGGER_LEVEL     = "warn"
    # Override SLACK_* with priority: override > defaults
    SLACK_OAUTH_ACCESS_TOKEN = coalesce(try(var.slack.override.common_lambda_log.oauth_access_token, null), local.slack_oauth_access_token)
    SLACK_CHANNEL_ID         = coalesce(try(var.slack.override.common_lambda_log.channel_id, null), var.slack.channel_id)
  }, local.devops_agent_webhook_locale_environment, local.devops_agent_webhook_hmac_secret_environment, var.common_lambda.log.aws_lambda_function.environment)
  function_name                 = "${var.name_prefix}cloudwatch-alarm-log-to-sns-to-slack"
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
  vpc_security_group_ids = local.lambda_vpc_security_group_ids[each.key]
  vpc_subnet_ids         = local.lambda_vpc_subnet_ids[each.key]
}
