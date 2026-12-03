#--------------------------------------------------------------
# CloudWatch Logs account-level retention policy (placeholder, disabled)
#--------------------------------------------------------------
# STATUS: NOT IMPLEMENTED. Waiting for the AWS provider to accept
# policy_type = "RETENTION_POLICY" in aws_cloudwatch_log_account_policy.
#   - Issue: https://github.com/hashicorp/terraform-provider-aws/issues/50870
#   - PR:    https://github.com/hashicorp/terraform-provider-aws/pull/50873
# AWS announced account-level retention policies on 2026-11-09.
#
# Constraints to confirm against the official documentation before enabling:
#   - The minimum retention of an account-level policy is reported to be 30 days
#     (per-log-group retention is the only way to set a shorter period).
#     var.cloudwatch_log_group.retention_in_days has no default and is set to 14 in
#     terraform.example.tfvars (per-service overrides may be shorter), so those values must be
#     raised or the policy scoped with selection_criteria (LogGroupNamePrefix).
#   - Policies are per account and per Region; there is one RETENTION_POLICY per
#     scope and a limit on the number of policies.
#   - enforcementMode: RETROACTIVE (apply to existing log groups) or NEW_ONLY.
#
# When the provider supports it:
#   1. Raise the provider lower bound in main_provider.tf to the release that
#      contains the change.
#   2. Add a variable (is_enabled default false, retention_in_days, enforcement_mode,
#      log_group_name_prefix) to variables.tf and to terraform.example.tfvars and
#      every environment's tfvars in the same change.
#   3. Uncomment and adapt the resource below (for_each over var.region.targets).
#   4. Update docs/how-to/configure-base-tfvars.md and the log retention docs.
#
# Draft only: the argument names and the policy_document / selection_criteria
# formats below come from the provider issue and are unverified.
# resource "aws_cloudwatch_log_account_policy" "retention" {
#   for_each = var.cloudwatch_log_account_retention.is_enabled ? toset(var.region.targets) : toset([])
#
#   region      = each.value
#   policy_name = "${var.name_prefix}retention"
#   policy_type = "RETENTION_POLICY"
#   policy_document = jsonencode({
#     enforcementMode = var.cloudwatch_log_account_retention.enforcement_mode
#     retentionInDays = var.cloudwatch_log_account_retention.retention_in_days
#   })
#   selection_criteria = "LogGroupNamePrefix = \"${var.cloudwatch_log_account_retention.log_group_name_prefix}\""
# }
