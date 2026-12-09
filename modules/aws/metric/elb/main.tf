#--------------------------------------------------------------
# Module: aws/metric/elb
# Purpose: Provide CloudWatch metric alarms for Application Load Balancers (ALB) with optional auto-discovery.
# Notes: Unified tagging; thresholds configurable; auto discovery filters via include/exclude lists; ALB only (AWS/ApplicationELB namespace).
#--------------------------------------------------------------
data "aws_region" "current" {}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  region = coalesce(var.region, data.aws_region.current.region)
}

#--------------------------------------------------------------
# Auto-discovery metric filter module
#--------------------------------------------------------------
module "helper" {
  source = "../../_internal/metric_helper"

  is_enabled = var.is_enabled

  base_threshold     = var.threshold
  create_auto        = var.create_auto_dimensions
  dimension_key      = "LoadBalancer"
  exclude_list       = var.auto_dimensions_exclude_list
  include_list       = var.auto_dimensions_include_list
  manual_dimensions  = var.dimensions
  source_list        = local.alb_dimension_values
  threshold_override = var.threshold_override
}

#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  url = "https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html"

  # CloudWatch LoadBalancer dimension value ("app/<name>/<id>") derived from the ALB ARN. NLB/GWLB use other namespaces and are excluded.
  alb_dimension_values = [
    for arn in try(data.aws_lbs.this[0].arns, []) : split(":loadbalancer/", arn)[1]
    if strcontains(arn, ":loadbalancer/app/")
  ]

  # Use filtered results from helper module
  list                 = module.helper.list
  effective_thresholds = module.helper.effective_thresholds
}
