#--------------------------------------------------------------
# For Redshift metric
#--------------------------------------------------------------
#--------------------------------------------------------------
# Provides a CloudWatch Alarm resource.
#--------------------------------------------------------------
module "aws_metric_redshift" {
  for_each = local.metric_regions["metric_resource_redshift"]

  source = "../../modules/aws/metric/redshift"

  is_enabled = each.value.is_enabled
  region     = local.monitor_regions[each.key]

  alarm_actions                = [module.aws_sns_subscription_lambda_metric[each.key].arn]
  auto_dimensions_exclude_list = each.value.auto_dimensions_exclude_list
  auto_dimensions_include_list = each.value.auto_dimensions_include_list
  create_auto_dimensions       = each.value.create_auto_dimensions
  create_auto_extra_dimensions = each.value.create_auto_extra_dimensions
  dimensions                   = each.value.dimensions
  extra_dimensions             = each.value.extra_dimensions
  name_prefix                  = var.name_prefix
  ok_actions                   = [module.aws_sns_subscription_lambda_metric[each.key].arn]
  period                       = each.value.period
  tags                         = var.tags
  threshold                    = each.value.threshold
  threshold_override           = each.value.threshold_override
}
