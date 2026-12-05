#--------------------------------------------------------------
# For API Gateway
#--------------------------------------------------------------
module "aws_api_gateway_create" {
  source = "../../modules/aws/api_gateway/create"

  is_enabled = var.report_csp.is_enabled
  region     = var.region.primary

  description                  = "This API is used for purposes such as reporting to the infrastructure."
  disable_execute_api_endpoint = false
  name                         = format("%s%s", var.name_prefix, "api")
}

#--------------------------------------------------------------
# Provides a CloudWatch Alarm resource.
#--------------------------------------------------------------
module "aws_api_gateway_report_csp" {
  source = "../../modules/aws/api_gateway/report_csp"

  is_enabled = var.report_csp.is_enabled
  region     = var.region.primary

  aws_api_gateway_rest_api_execution_arn    = var.report_csp.is_enabled ? module.aws_api_gateway_create.execution_arn : ""
  aws_api_gateway_rest_api_id               = var.report_csp.is_enabled ? module.aws_api_gateway_create.id : ""
  aws_api_gateway_rest_api_root_resource_id = var.report_csp.is_enabled ? module.aws_api_gateway_create.root_resource_id : ""
  lambda_function_aws_cloudwatch_log_group = {
    kms_key_id        = module.kms_key["primary"].key_arn
    retention_in_days = var.cloudwatch_log_group.retention_in_days
  }
  lambda_function_environment = {
    LOGGER_FORMATTER = "json"
    LOGGER_OUT       = "stdout"
    LOGGER_LEVEL     = "warn"
    # Override SLACK_* with priority: override > defaults
    SLACK_OAUTH_ACCESS_TOKEN = coalesce(try(var.slack.override.apigateway_report_csp.oauth_access_token, null), local.slack_oauth_access_token)
    SLACK_CHANNEL_ID         = coalesce(try(var.slack.override.apigateway_report_csp.channel_id, null), var.slack.channel_id)
  }
  # Current effective stage settings (API Gateway defaults); passed explicitly because the module defaults are now safer.
  method_settings = {
    metrics_enabled        = false
    throttling_burst_limit = -1
    throttling_rate_limit  = -1
  }
  name_prefix = var.name_prefix
  role_arn    = module.aws_iam_role_lambda.arn
  tags        = var.tags
  vpc_config = var.common_lambda.vpc.is_enabled ? [
    {
      security_group_ids = local.lambda_vpc_security_group_ids["primary"]
      subnet_ids         = local.lambda_vpc_subnet_ids["primary"]
    }
  ] : []
}

output "report_csp_endpoint" {
  description = "Endpoint to report CSP. method is POST."
  value       = module.aws_api_gateway_report_csp.endpoint
}
