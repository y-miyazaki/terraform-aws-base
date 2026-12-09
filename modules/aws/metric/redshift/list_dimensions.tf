data "external" "list_dimensions" {
  count = var.is_enabled && var.create_auto_extra_dimensions ? 1 : 0

  program = ["bash", "${path.module}/scripts/list_dimensions.sh", local.region]
}
