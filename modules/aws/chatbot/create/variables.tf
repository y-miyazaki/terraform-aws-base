#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "name" {
  type        = string
  description = "(Required) Base name prefix for all Chatbot related resources."
}

variable "slack_channel_id" {
  type        = string
  description = "(Required) Set the Slack channel ID."
}

variable "slack_team_id" {
  type        = string
  description = "(Required) Set the Slack workspace ID."
}

variable "logging_level" {
  type        = string
  description = "(Optional) Specifies the logging level for this configuration: ERROR, INFO or NONE."
  default     = "ERROR"
}

variable "guardrail_policy_arns" {
  type        = list(string)
  description = "(Optional) IAM policy ARNs applied as channel guardrails (maximum permissions available to chat members). Defaults to ReadOnlyAccess. When the argument is unset the service applies AdministratorAccess, so callers that need the previous behavior must pass it explicitly."
  default     = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
}

variable "sns_topic_arns" {
  type        = list(string)
  description = "(Required) Specify the SNS topic ARNs to notify Chatbot."
}

variable "tags" {
  type        = map(any)
  description = "(Optional) Key-value map of resource tags."
  default     = null
}

variable "region" {
  type        = string
  description = "(Optional) AWS region. Defaults to provider region."
  default     = null
}
