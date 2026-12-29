#--------------------------------------------------------------
# Locals
#--------------------------------------------------------------
locals {
  # VPC settings of the Lambda functions (empty when the functions run outside a VPC).
  lambda_vpc_security_group_ids = var.common_lambda.vpc.is_enabled ? var.common_lambda.vpc.create_vpc ? aws_security_group.lambda_vpc[*].id : [var.common_lambda.vpc.exists.security_group_id] : []
  lambda_vpc_subnet_ids         = var.common_lambda.vpc.is_enabled ? var.common_lambda.vpc.create_vpc ? module.lambda_vpc.private_subnets : var.common_lambda.vpc.exists.private_subnets : []
}
