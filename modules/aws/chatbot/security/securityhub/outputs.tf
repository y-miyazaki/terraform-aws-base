output "sns_topic_arn" {
  description = "ARN of the SNS topic for Security Hub notifications (null when the module is disabled)"
  value       = var.is_enabled ? aws_sns_topic.this[0].arn : null
}
