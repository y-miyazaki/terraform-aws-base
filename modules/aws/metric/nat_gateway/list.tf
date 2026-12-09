data "aws_nat_gateways" "this" {
  count = var.is_enabled && var.create_auto_dimensions ? 1 : 0

  region = local.region
}
