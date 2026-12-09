#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "name_prefix" {
  type        = string
  description = "(Required) Prefix for all resource names."
}

variable "lambda_zip_base_path" {
  type        = string
  description = "(Required) Base path to Lambda zip files (e.g., ../../lambda/outputs)."
}

variable "slack" {
  type = object({
    # (Required) Slack channel ID for approval notifications.
    approver_channel_id = string
    # (Required) ARN of the Secrets Manager secret (same Region as the Lambda function) that holds the Slack bot OAuth token (JSON key bot_token) and the
    # signing secret for request verification (JSON key signing_secret). The Lambda function reads it at run time; the execution role gets secretsmanager:GetSecretValue on it.
    secret_arn = string
    # (Optional) Slack User ID → Identity Center User ID mapping. Required only for users whose Slack email does not match Identity Center UserName.
    user_mappings = optional(map(string), {})
    # (Optional) Whether to create the /workflow/request endpoint for Slack Workflow Builder webhooks. The shared secret (x-workflow-secret header) is not a variable: the Lambda function reads it
    # at run time from the Slack secret (JSON key workflow_secret, secret_arn). Requires a Lambda build that reads it from the secret; see the module README. Default false.
    workflow_enabled = optional(bool, false)
  })
  description = "(Required) Slack App credentials and configuration."
}

variable "ssm_parameter_prefix" {
  type        = string
  description = "(Optional) SSM Parameter Store prefix for JIT access configuration."
  default     = "/jit-access"
}

variable "profiles" {
  type = map(object({
    # (Required) AWS account ID for the permission set assignment.
    account_id = string
    # (Required) Permission Set name to assign (resolved to its ARN via data source).
    permission_set_name = string
    # (Required) Maximum allowed duration in minutes.
    max_duration_minutes = number
    # (Required) List of Slack user IDs who can approve requests for this profile.
    approvers = list(string)
    # (Optional) Human-readable description of this profile.
    description = optional(string, "")
  }))
  description = "(Required) Map of JIT access profiles. Key is the profile name."

  validation {
    condition     = alltrue([for profile in var.profiles : can(regex("^[\\w+=,.@-]{1,32}$", profile.permission_set_name))])
    error_message = "permission_set_name must be 1-32 characters of letters, digits, and + = , . @ - _ (the IAM Identity Center permission set name)."
  }
}

variable "cleanup_schedule_expression" {
  type        = string
  description = "(Optional) EventBridge schedule expression for the cleanup checker."
  default     = "rate(15 minutes)"
}

variable "lambda_log_retention_days" {
  type        = number
  description = "(Optional) CloudWatch Logs retention in days for Lambda functions."
  default     = 30
}

variable "lambda_memory_size" {
  type        = number
  description = "(Optional) Memory size in MB for Lambda functions."
  default     = 128
}

variable "lambda_timeout" {
  type        = number
  description = "(Optional) Timeout in seconds for Lambda functions."
  default     = 300
}

variable "timezone" {
  type        = string
  description = "(Optional) Timezone for Lambda functions (TZ environment variable)."
  default     = "UTC"
}

variable "kms_key_arn" {
  type        = string
  description = "(Optional) KMS key ARN for encrypting CloudWatch Logs, DynamoDB, SQS, SNS and the Step Functions state machine."
  default     = null
}

variable "vpc_config" {
  type = object({
    # (Required) List of subnet IDs for Lambda VPC configuration.
    subnet_ids = list(string)
    # (Required) List of security group IDs for Lambda VPC configuration.
    security_group_ids = list(string)
  })
  description = "(Optional) VPC configuration for Lambda functions. Set to null to disable VPC."
  default     = null
}

variable "waf_enabled" {
  type        = bool
  description = "(Optional) Whether to associate a WAFv2 Web ACL with the API Gateway stage."
  default     = false
}

variable "waf_web_acl_arn" {
  type        = string
  description = "(Optional) ARN of the WAFv2 Web ACL to associate with the API Gateway stage. Required when waf_enabled is true."
  default     = null
}

variable "tags" {
  type        = map(any)
  description = "(Optional) A mapping of tags to assign to the resource."
  default     = null
}

variable "region" {
  type        = string
  description = "(Optional) AWS region. Defaults to provider region."
  default     = null
}

variable "dlq_alarm_actions" {
  type        = list(string)
  description = "(Optional) ARNs (for example SNS topics) notified when the DLQ alarm enters ALARM state. When the topic is encrypted with a customer managed key, the key policy must allow cloudwatch.amazonaws.com to kms:Decrypt and kms:GenerateDataKey*."
  default     = []
}

variable "dlq_ok_actions" {
  type        = list(string)
  description = "(Optional) ARNs (for example SNS topics) notified when the DLQ alarm returns to OK state."
  default     = []
}
