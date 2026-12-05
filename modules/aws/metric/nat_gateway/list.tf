data "aws_nat_gateways" "this" {
  region = local.region
}
