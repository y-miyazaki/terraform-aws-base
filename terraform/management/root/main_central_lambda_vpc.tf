#--------------------------------------------------------------
# VPC for Lambda
#--------------------------------------------------------------
#--------------------------------------------------------------
# Creates a dedicated VPC for Lambda functions when VPC-enabled Lambda
# execution is required. This VPC provides network isolation and enables
# Lambda functions to access resources in private subnets.
#
# Features:
# - Private and public subnets across multiple availability zones
# - NAT Gateway for outbound internet access from private subnets
# - VPC Flow Logs for network traffic monitoring
# - DNS support for internal service discovery
#
# This VPC is only created when:
# - var.common_lambda.vpc.is_enabled = true
# - var.common_lambda.vpc.create_vpc = true
#
# Reference:
# https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/latest
#--------------------------------------------------------------
data "aws_availability_zones" "lambda_vpc" {
  region = var.region.primary
  state  = "available"
}

module "lambda_vpc" {
  source = "terraform-aws-modules/vpc/aws"
  # terraform-aws-modules/vpc/aws: EOL not published (semver releases); check before upgrading: https://github.com/terraform-aws-modules/terraform-aws-vpc/releases
  version = "6.9.0"

  region = var.region.primary

  # Subnet configuration across availability zones
  azs                                  = slice(data.aws_availability_zones.lambda_vpc.names, 0, min(3, length(data.aws_availability_zones.lambda_vpc.names)))
  cidr                                 = var.common_lambda.vpc.new.cidr
  create_flow_log_cloudwatch_iam_role  = var.common_lambda.vpc.new.create_flow_log_cloudwatch_iam_role
  create_flow_log_cloudwatch_log_group = var.common_lambda.vpc.new.create_flow_log_cloudwatch_log_group
  create_vpc                           = var.common_lambda.vpc.is_enabled && var.common_lambda.vpc.create_vpc
  default_security_group_egress        = []
  default_security_group_ingress       = []
  # DNS settings for service discovery
  enable_dns_hostnames = var.common_lambda.vpc.new.enable_dns_hostnames
  enable_dns_support   = var.common_lambda.vpc.new.enable_dns_support
  # VPC Flow Logs for network monitoring
  enable_flow_log = var.common_lambda.vpc.new.enable_flow_log
  # NAT Gateway for private subnet internet access
  enable_nat_gateway = var.common_lambda.vpc.new.enable_nat_gateway
  # VPN Gateway for on-premises connectivity
  enable_vpn_gateway                              = var.common_lambda.vpc.new.enable_vpn_gateway
  flow_log_cloudwatch_log_group_kms_key_id        = module.kms_key["root"].key_arn
  flow_log_cloudwatch_log_group_retention_in_days = coalesce(try(var.cloudwatch_log_group.override.common_lambda_vpc_flow_log.retention_in_days, null), var.cloudwatch_log_group.retention_in_days)
  flow_log_file_format                            = var.common_lambda.vpc.new.flow_log_file_format
  manage_default_security_group                   = true
  # Disable default resource management
  manage_default_vpc = false
  # Basic VPC configuration
  name                   = "${var.name_prefix}${var.common_lambda.vpc.new.name}"
  one_nat_gateway_per_az = var.common_lambda.vpc.new.one_nat_gateway_per_az
  private_subnets        = var.common_lambda.vpc.new.private_subnets
  public_subnets         = var.common_lambda.vpc.new.public_subnets
  single_nat_gateway     = var.common_lambda.vpc.new.single_nat_gateway

  tags = var.tags
}

#--------------------------------------------------------------
# Security group for Lambda functions in the dedicated VPC
#--------------------------------------------------------------
# The default security group of the VPC is kept closed (no rules), so the Lambda
# functions need their own egress-only group to reach AWS APIs and Slack.
# Egress stays open: the functions call AWS APIs and external endpoints (Slack).
# trivy:ignore:AWS-0104
resource "aws_security_group" "lambda_vpc" {
  count = var.common_lambda.vpc.is_enabled && var.common_lambda.vpc.create_vpc ? 1 : 0

  region      = var.region.primary
  description = "Egress-only security group for Lambda functions"
  name_prefix = "${var.name_prefix}lambda-vpc-sg-"
  tags        = merge(var.tags, { Name = "${var.name_prefix}lambda-vpc-sg" })
  vpc_id      = module.lambda_vpc.vpc_id

  egress {
    description = "Allow outbound all"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    #tfsec:ignore:AWS009
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

#--------------------------------------------------------------
# Output
#--------------------------------------------------------------
# Exports VPC resource IDs for use by Lambda function modules.
# These outputs are referenced by Lambda configurations that require
# VPC connectivity.
#--------------------------------------------------------------

# VPC ID for Lambda functions
output "lambda_vpc_id" {
  description = "The ID of the VPC created for Lambda functions"
  value       = module.lambda_vpc.vpc_id
}

# Private subnet IDs for Lambda execution
output "lambda_vpc_private_subnet" {
  description = "List of private subnet IDs where Lambda functions will be deployed"
  value       = module.lambda_vpc.private_subnets
}

# Default security group for Lambda VPC
output "lambda_vpc_default_security_group_id" {
  description = "The ID of the default security group for Lambda VPC"
  value       = module.lambda_vpc.default_security_group_id
}
