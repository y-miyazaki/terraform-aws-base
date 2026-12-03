#--------------------------------------------------------------
# For Budgets
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides a resource to manage CloudWatch Rule and CloudWatch Events.
#--------------------------------------------------------------
module "aws_budgets_create" {
  source = "../../../modules/aws/budgets/create"

  is_enabled = var.budgets.is_enabled
  region     = var.region.primary

  aws_budgets_budget = {
    name         = "${var.name_prefix}${var.budgets.aws_budgets_budget.name}"
    budget_type  = "COST"
    cost_filter  = var.budgets.aws_budgets_budget.cost_filter
    cost_types   = []
    limit_amount = var.budgets.aws_budgets_budget.limit_amount
    time_unit    = var.budgets.aws_budgets_budget.time_unit
    notification = var.budgets.aws_budgets_budget.notification
  }
}

#--------------------------------------------------------------
# Provides a CloudWatch Events Schedule resource for Budgets
#--------------------------------------------------------------
# NOTE: target dead_letter_config is intentionally omitted for now (no DLQ consumer or alarm exists yet).
# Failed invocations are retried per retry_policy and then dropped. Add a DLQ with a depth alarm to enable.
resource "aws_scheduler_schedule" "budgets" {
  count = var.budgets.is_enabled ? 1 : 0

  region              = var.region.primary
  description         = var.budgets.aws_eventbridge_schedule.description
  name                = "${var.name_prefix}${var.budgets.aws_eventbridge_schedule.name}"
  schedule_expression = var.budgets.aws_eventbridge_schedule.schedule_expression
  state               = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }
  target {
    arn      = module.lambda_function_budgets.lambda_function_arn
    role_arn = module.aws_iam_role_eventbridge.arn
    retry_policy {
      maximum_event_age_in_seconds = 3600
      maximum_retry_attempts       = 3
    }
  }
}

#--------------------------------------------------------------
# Create Lambda function for Budgets
# https://registry.terraform.io/modules/terraform-aws-modules/lambda/aws/latest
#--------------------------------------------------------------
# tfsec:ignore:aws-lambda-enable-tracing
module "lambda_function_budgets" {
  source = "terraform-aws-modules/lambda/aws"
  # terraform-aws-modules/lambda/aws 8.13.2: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-lambda/releases
  version = "8.13.3"

  create = var.budgets.is_enabled
  region = var.region.primary

  allowed_triggers = {
    trigger = {
      action              = "lambda:InvokeFunction"
      event_source_token  = null
      principal           = "scheduler.amazonaws.com"
      qualifier           = null
      source_account      = null
      source_arn          = try(aws_scheduler_schedule.budgets[0].arn, null)
      statement_id        = "BudgetsDetection"
      statement_id_prefix = null
    }
  }
  architectures                     = ["arm64"]
  attach_network_policy             = var.common_lambda.vpc.is_enabled
  cloudwatch_logs_kms_key_id        = module.kms_key["root"].key_arn
  cloudwatch_logs_retention_in_days = coalesce(try(var.cloudwatch_log_group.override.budgets.retention_in_days, null), var.cloudwatch_log_group.retention_in_days)
  # create_async_event_config is set on every Lambda by policy; it only takes effect for asynchronous invocations.
  create_async_event_config                   = true
  create_current_version_allowed_triggers     = false
  create_package                              = false
  create_role                                 = false
  create_unqualified_alias_async_event_config = false
  description                                 = "This program sends the result of Budgets(All) to Slack."
  environment_variables = merge({
    LOGGER_FORMATTER = "json"
    LOGGER_OUT       = "stdout"
    LOGGER_LEVEL     = "warn"
    # Override SLACK_* with priority: override > defaults
    SLACK_OAUTH_ACCESS_TOKEN = coalesce(try(var.slack.override.budgets.oauth_access_token, null), var.slack.oauth_access_token)
    SLACK_CHANNEL_ID         = coalesce(try(var.slack.override.budgets.channel_id, null), var.slack.channel_id)
  }, var.budgets.aws_lambda_function.environment)
  function_name                 = "${var.name_prefix}cloudwatch-schedule-budgets-all-to-slack"
  handler                       = "cloudwatch_schedule_budgets_all_to_slack"
  lambda_role                   = module.aws_iam_role_lambda.arn
  layers                        = []
  local_existing_package        = "../../../lambda/outputs/go_cloudwatch_schedule_budgets_all_to_slack.zip"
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
}
