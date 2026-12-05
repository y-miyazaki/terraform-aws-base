#--------------------------------------------------------------
# Module: aws/api_gateway/report_csp
# Purpose: Expose a POST /report-csp endpoint via API Gateway integrated with a Lambda to send CSP violation reports to Slack.
# Notes: Adds deployment and stage with optional access logs; tagging to be unified via future refactor (currently passed through); future improvement: enable access logging and WAF association.
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Provides an API Gateway Resource.
#--------------------------------------------------------------
resource "aws_api_gateway_resource" "this" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  parent_id   = var.aws_api_gateway_rest_api_root_resource_id
  path_part   = "report-csp"
  rest_api_id = var.aws_api_gateway_rest_api_id
}

#--------------------------------------------------------------
# Provides a HTTP Method for an API Gateway Resource.
#--------------------------------------------------------------
resource "aws_api_gateway_method" "this" {
  count = var.is_enabled ? 1 : 0

  region        = local.region
  authorization = "NONE"
  http_method   = "POST"
  resource_id   = aws_api_gateway_resource.this[0].id
  rest_api_id   = var.aws_api_gateway_rest_api_id
}

#--------------------------------------------------------------
# Manages an API Gateway REST Deployment.
# A deployment is a snapshot of the REST API configuration.
# The deployment can then be published to callable endpoints via the aws_api_gateway_stage
# resource and optionally managed further with the aws_api_gateway_base_path_mapping resource,
# aws_api_gateway_domain_name resource, and aws_api_method_settings resource.
# For more information, see the API Gateway Developer Guide.
#--------------------------------------------------------------
resource "aws_api_gateway_deployment" "this" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  rest_api_id = var.aws_api_gateway_rest_api_id
  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.this[0].id,
      aws_api_gateway_method.this[0].id,
      aws_api_gateway_integration.this[0].id,
      aws_api_gateway_integration.this[0].uri,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

#--------------------------------------------------------------
# Manages an API Gateway Stage.
# A stage is a named reference to a deployment, which can be done via
# the aws_api_gateway_deployment resource. Stages can be optionally managed further
# with the aws_api_gateway_base_path_mapping resource, aws_api_gateway_domain_name resource,
# and aws_api_method_settings resource. For more information, see the API Gateway Developer Guide.
#--------------------------------------------------------------
# tfsec:ignore:aws-api-gateway-enable-access-logging
resource "aws_api_gateway_stage" "this" {
  count = var.is_enabled ? 1 : 0

  region        = local.region
  deployment_id = aws_api_gateway_deployment.this[0].id
  rest_api_id   = var.aws_api_gateway_rest_api_id
  stage_name    = "base"
  tags          = merge(var.tags, { Name = "${var.name_prefix}report-csp" })
  dynamic "access_log_settings" {
    for_each = length(keys(var.access_log_settings)) == 0 ? [] : [var.access_log_settings]

    content {
      destination_arn = try(access_log_settings.value.destination_arn, null)
      format          = try(access_log_settings.value.format, null)
    }
  }
}

#--------------------------------------------------------------
# Provides API Gateway method settings (throttling and CloudWatch metrics) for all methods of the stage.
# -1 for a throttling limit means unlimited (the API Gateway default).
#--------------------------------------------------------------
resource "aws_api_gateway_method_settings" "this" {
  count = var.is_enabled ? 1 : 0

  region      = local.region
  method_path = "*/*"
  rest_api_id = var.aws_api_gateway_rest_api_id
  stage_name  = aws_api_gateway_stage.this[0].stage_name

  settings {
    metrics_enabled        = var.method_settings.metrics_enabled
    throttling_burst_limit = var.method_settings.throttling_burst_limit
    throttling_rate_limit  = var.method_settings.throttling_rate_limit
  }
}

#--------------------------------------------------------------
# Provides a WAFv2 Web ACL association for the stage (optional).
#--------------------------------------------------------------
resource "aws_wafv2_web_acl_association" "this" {
  count = var.is_enabled && var.waf_web_acl_arn != null ? 1 : 0

  region       = local.region
  resource_arn = aws_api_gateway_stage.this[0].arn
  web_acl_arn  = var.waf_web_acl_arn
}

#--------------------------------------------------------------
# Create Lambda function
# For CSP report handler
#--------------------------------------------------------------
module "aws_lambda_create_lambda_report_csp" {
  source = "terraform-aws-modules/lambda/aws"
  # terraform-aws-modules/lambda/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-lambda/releases
  version = "8.13.3"

  create = var.is_enabled
  region = local.region

  allowed_triggers = var.is_enabled ? {
    trigger = {
      action              = "lambda:InvokeFunction"
      event_source_token  = null
      principal           = "apigateway.amazonaws.com"
      qualifier           = null
      source_account      = null
      source_arn          = "${var.aws_api_gateway_rest_api_execution_arn}/*/*"
      statement_id        = "APIGatewayInvokeReportCSP"
      statement_id_prefix = null
    }
  } : {}
  architectures                     = ["arm64"]
  attach_network_policy             = length(var.vpc_config) > 0
  cloudwatch_logs_kms_key_id        = try(var.lambda_function_aws_cloudwatch_log_group.kms_key_id, null)
  cloudwatch_logs_retention_in_days = try(var.lambda_function_aws_cloudwatch_log_group.retention_in_days, null)
  # create_async_event_config is set on every Lambda by policy; it only takes effect for asynchronous invocations.
  # This function is invoked synchronously by API Gateway (AWS_PROXY), so the values below have no effect.
  create_async_event_config                   = true
  create_current_version_allowed_triggers     = false
  create_package                              = false
  create_role                                 = false
  create_unqualified_alias_async_event_config = false
  description                                 = "This program sends the result of report csp to Slack."
  environment_variables                       = var.lambda_function_environment
  function_name                               = "${var.name_prefix}report-csp"
  handler                                     = "report_csp"
  lambda_role                                 = var.role_arn
  layers                                      = []
  local_existing_package                      = "${path.module}/../../../../lambda/outputs/api/go_report_csp.zip"
  logging_application_log_level               = "WARN"
  logging_log_format                          = "JSON"
  logging_system_log_level                    = "WARN"
  maximum_event_age_in_seconds                = 21600
  maximum_retry_attempts                      = 2
  memory_size                                 = 128
  publish                                     = false
  # provided.al2023 (OS-only runtime): Lambda deprecation date 2029-06-30 (block create 2029-07-31 / block update 2029-08-31).
  # Check before upgrading: https://docs.aws.amazon.com/lambda/latest/dg/lambda-runtimes.html#runtimes-supported
  runtime = "provided.al2023"
  tags    = var.tags
  # NOTE: API Gateway REST integrations time out at 29 seconds by default, so the HTTP caller never waits longer than that; the function itself may run up to this value (left unchanged).
  timeout                = 300
  tracing_mode           = "PassThrough"
  vpc_security_group_ids = length(var.vpc_config) > 0 ? try(var.vpc_config[0]["security_group_ids"], []) : []
  vpc_subnet_ids         = length(var.vpc_config) > 0 ? try(var.vpc_config[0]["subnet_ids"], []) : []
}

#--------------------------------------------------------------
# Provides an HTTP Method Integration for an API Gateway Integration.
#--------------------------------------------------------------
resource "aws_api_gateway_integration" "this" {
  count = var.is_enabled ? 1 : 0

  region                  = local.region
  http_method             = aws_api_gateway_method.this[0].http_method
  integration_http_method = "POST"
  resource_id             = aws_api_gateway_method.this[0].resource_id
  rest_api_id             = var.aws_api_gateway_rest_api_id
  type                    = "AWS_PROXY"
  uri                     = module.aws_lambda_create_lambda_report_csp.lambda_function_invoke_arn
}
