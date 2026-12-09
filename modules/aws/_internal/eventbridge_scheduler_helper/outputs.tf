#--------------------------------------------------------------
# Outputs for eventbridge_scheduler_helper internal module
#--------------------------------------------------------------

output "schedules" {
  description = "Map of schedules for for_each usage. Key is unique identifier, value contains schedule configuration."
  value       = local.schedules
}

output "should_use_auto" {
  description = "Whether to use auto-discovered schedules (true) or manual (false)"
  value       = var.is_enabled && var.create_auto_schedules
}

output "schedule_count" {
  description = "Number of schedules after filtering"
  value       = length(local.schedules)
}
