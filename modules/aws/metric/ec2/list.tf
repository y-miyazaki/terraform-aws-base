data "aws_instances" "this" {
  count = var.is_enabled && var.create_auto_dimensions ? 1 : 0

  region = local.region

  instance_state_names = [
    "pending",
    "running",
    "stopped",
    "stopping",
  ]
}
