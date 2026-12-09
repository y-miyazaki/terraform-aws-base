#--------------------------------------------------------------
# module outputs
#--------------------------------------------------------------
output "schedules" {
  description = "Map of schedules being managed"
  value       = local.schedules
}

output "start_autoscaling_schedule_arns" {
  description = "ARNs of start schedules that restore autoscaling min/max capacity"
  value       = { for k, v in aws_scheduler_schedule.start_autoscaling : k => v.arn }
}

output "start_schedule_arns" {
  description = "ARNs of start schedules"
  value       = { for k, v in aws_scheduler_schedule.start : k => v.arn }
}

output "stop_autoscaling_schedule_arns" {
  description = "ARNs of stop schedules that set autoscaling min/max capacity to 0"
  value       = { for k, v in aws_scheduler_schedule.stop_autoscaling : k => v.arn }
}

output "stop_schedule_arns" {
  description = "ARNs of stop schedules"
  value       = { for k, v in aws_scheduler_schedule.stop : k => v.arn }
}
