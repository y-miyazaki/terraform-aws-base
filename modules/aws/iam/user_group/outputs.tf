output "iam_user_login_profile" {
  description = "IAM user login profiles keyed by user (contains the PGP-encrypted initial password; handle as sensitive)"
  value       = var.is_enabled ? aws_iam_user_login_profile.this : {}
}
output "iam_access_key" {
  description = "IAM access keys keyed by user (contains secrets; handle as sensitive)"
  value       = var.is_enabled ? aws_iam_access_key.this : {}
}
