#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "name_prefix" {
  type        = string
  description = "(Optional) Name prefix of all resources."
  default     = ""
}

variable "is_enabled" {
  type        = bool
  description = "(Optional) A boolean flag to enable/disable the IAM Access Analyzer notification. Defaults true."
  default     = true
}

variable "kms_master_key_id" {
  type        = string
  description = "(Optional) Customer managed KMS key ID or ARN to encrypt the SNS topic. Do not use the AWS managed key (alias/aws/sns): EventBridge cannot publish to a topic encrypted with it. The key policy MUST allow the events.amazonaws.com service principal (kms:Decrypt and kms:GenerateDataKey*; scope with aws:SourceArn of the rule of this module) and allow AWS Chatbot / the subscribing endpoint to decrypt as required, otherwise findings are silently dropped. This module does not manage the key policy."
  default     = null

  validation {
    condition     = var.kms_master_key_id == null || !startswith(var.kms_master_key_id, "alias/aws/")
    error_message = "kms_master_key_id must be a customer managed key; the AWS managed key alias/aws/sns does not allow EventBridge to publish."
  }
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

variable "retry_policy" {
  type = object({
    # The maximum amount of time, in seconds, to continue to make retry attempts.
    maximum_event_age_in_seconds = number
    # The maximum number of retry attempts to make before the request fails.
    maximum_retry_attempts = number
  })
  description = "(Optional) Retry policy of the EventBridge target. Defaults to the EventBridge defaults (24 hours, 185 attempts). Events are dropped after the retries are exhausted because no dead-letter queue is configured."
  default = {
    maximum_event_age_in_seconds = 86400
    maximum_retry_attempts       = 185
  }
}
