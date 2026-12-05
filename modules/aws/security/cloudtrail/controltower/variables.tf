#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "is_enabled" {
  type        = bool
  description = "(Optional) A boolean flag to enable/disable settings of CloudTrail. Defaults true."
  default     = true
}

variable "aws_sns_topic" {
  type = object(
    {
      # The name of the topic. Topic names must be made up of only uppercase and lowercase ASCII letters, numbers, underscores, and hyphens, and must be between 1 and 256 characters long. For a FIFO (first-in-first-out) topic, the name must end with the .fifo suffix. If omitted, Terraform will assign a random, unique name. Conflicts with name_prefix
      name = string
      # Creates a unique name beginning with the specified prefix. Conflicts with name
      name_prefix = string
      # The display name for the topic
      display_name = string
      # The fully-formed AWS policy as JSON. For more information about building AWS IAM policy documents with Terraform, see the AWS IAM Policy Document Guide.
      delivery_policy = string
      # The IAM role permitted to receive success feedback for this topic
      application_success_feedback_role_arn = string
      # Percentage of success to sample
      application_success_feedback_sample_rate = string
      # IAM role for failure feedback
      application_failure_feedback_role_arn = string
      # The IAM role permitted to receive success feedback for this topic
      http_success_feedback_role_arn = string
      # Percentage of success to sample
      http_success_feedback_sample_rate = string
      # IAM role for failure feedback
      http_failure_feedback_role_arn = string
      # The IAM role permitted to receive success feedback for this topic
      lambda_success_feedback_role_arn = string
      # Percentage of success to sample
      lambda_success_feedback_sample_rate = string
      # IAM role for failure feedback
      lambda_failure_feedback_role_arn = string
      # The fully-formed AWS policy as JSON. If omitted, the AWS default topic policy is used.
      policy = optional(string)
      # The IAM role permitted to receive success feedback for this topic
      sqs_success_feedback_role_arn = string
      # Percentage of success to sample
      sqs_success_feedback_sample_rate = string
      # IAM role for failure feedback
      sqs_failure_feedback_role_arn = string
    }
  )
  description = "(Required) The resource of aws_sns_topic."
}

variable "aws_sns_topic_subscription" {
  type = object(
    {
      # Endpoint to send data to. The contents vary with the protocol. See details below.
      endpoint = string
      # Protocol to use. Valid values are: sqs, sms, lambda, firehose, and application. Protocols email, email-json, http and https are also valid but partially supported. See details below.
      protocol = string
      # Integer indicating number of minutes to wait in retrying mode for fetching subscription arn before marking it as failure. Only applicable for http and https protocols. Default is 1.
      confirmation_timeout_in_minutes = number
      # JSON String with the delivery policy (retries, backoff, etc.) that will be used in the subscription - this only applies to HTTP/S subscriptions. Refer to the SNS docs for more details.
      delivery_policy = string
      # Whether the endpoint is capable of auto confirming subscription (e.g., PagerDuty). Default is false.
      endpoint_auto_confirms = bool
      # JSON String with the filter policy that will be used in the subscription to filter messages seen by the target resource. Refer to the SNS docs for more details.
      filter_policy = string
      # Whether to enable raw message delivery (the original message is directly passed, not wrapped in JSON with the original message in the message property). Default is false.
      raw_message_delivery = string
      # JSON String with the redrive policy that will be used in the subscription. Refer to the SNS docs for more details.
      redrive_policy = string
    }
  )
  description = "(Required) The resource of aws_sns_topic_subscription."
}

variable "cloudtrail_log_group_name" {
  type        = string
  description = "(Optional) CloudTrail log group name."
  default     = "aws-controltower/CloudTrailLogs"
}

variable "cloudwatch_2_event_exclusions" {
  type = list(object({
    event_source      = optional(string)
    event_name        = optional(string)
    user_identity_arn = optional(string)
  }))
  description = "(Optional) Exclusions from CloudWatch.2 unauthorized API call detection. An event is excluded only when all the keys that are set (eventSource, eventName, userIdentity.arn) match; at least one key is required. An exclusion with only user_identity_arn ignores every event from that principal. Wildcards (*) are allowed in user_identity_arn."
  default     = []

  validation {
    condition = alltrue([
      for e in var.cloudwatch_2_event_exclusions :
      e.event_source != null || e.event_name != null || e.user_identity_arn != null
    ])
    error_message = "Each cloudwatch_2_event_exclusions entry must set at least one of event_source, event_name, user_identity_arn."
  }

  validation {
    condition = alltrue(flatten([
      for e in var.cloudwatch_2_event_exclusions : [
        for v in [e.event_source, e.event_name, e.user_identity_arn] :
        v == null ? true : (length(v) > 0 && !can(regex("[\"\\\\]", v)))
      ]
    ]))
    error_message = "cloudwatch_2_event_exclusions values must not be empty or contain double quotes or backslashes."
  }
}

variable "cloudwatch_4_event_exclusions" {
  type = list(object({
    event_source      = optional(string)
    event_name        = optional(string)
    role_name         = optional(string)
    user_identity_arn = optional(string)
  }))
  description = "(Optional) Exclusions from CloudWatch.4 IAM policy change detection. An event is excluded only when all the keys that are set (eventSource, eventName, userIdentity.arn, requestParameters.roleName) match; at least one key is required. Wildcards (*) are allowed."
  default     = []

  validation {
    condition = alltrue([
      for e in var.cloudwatch_4_event_exclusions :
      e.event_source != null || e.event_name != null || e.role_name != null || e.user_identity_arn != null
    ])
    error_message = "Each cloudwatch_4_event_exclusions entry must set at least one of event_source, event_name, role_name, user_identity_arn."
  }

  validation {
    condition = alltrue(flatten([
      for e in var.cloudwatch_4_event_exclusions : [
        for v in [e.event_source, e.event_name, e.role_name, e.user_identity_arn] :
        v == null ? true : (length(v) > 0 && !can(regex("[\"\\\\]", v)))
      ]
    ]))
    error_message = "cloudwatch_4_event_exclusions values must not be empty or contain double quotes or backslashes."
  }
}

variable "cloudwatch_name_prefix" {
  type        = string
  description = "(Required) CloudWatch Filter/Alarm name prefix."
}

variable "console_login_failure_threshold" {
  type        = number
  description = "(Optional) Number of failed AWS Management Console sign-ins within 5 minutes that triggers the alarm. Defaults 5."
  default     = 5

  validation {
    condition     = var.console_login_failure_threshold >= 1 && var.console_login_failure_threshold == floor(var.console_login_failure_threshold)
    error_message = "console_login_failure_threshold must be an integer of 1 or more."
  }
}

variable "identity_center_login_failure_threshold" {
  type        = number
  description = "(Optional) Number of failed IAM Identity Center sign-in credential verifications within 5 minutes that triggers the alarm. Defaults 10."
  default     = 10

  validation {
    condition     = var.identity_center_login_failure_threshold >= 1 && var.identity_center_login_failure_threshold == floor(var.identity_center_login_failure_threshold)
    error_message = "identity_center_login_failure_threshold must be an integer of 1 or more."
  }
}

variable "sns_kms_master_key_id" {
  type        = string
  description = "(Optional) The KMS master key."
  default     = null
}

variable "tags" {
  type        = map(any)
  description = "(Optional) Key-value map of resource tags."
  default     = null
}

variable "unauthorized_operation_burst_threshold" {
  type        = number
  description = "(Optional) Number of UnauthorizedOperation/AccessDenied API errors (after cloudwatch_2_event_exclusions) within 5 minutes that triggers the alarm. Defaults 100."
  default     = 100

  validation {
    condition     = var.unauthorized_operation_burst_threshold >= 1 && var.unauthorized_operation_burst_threshold == floor(var.unauthorized_operation_burst_threshold)
    error_message = "unauthorized_operation_burst_threshold must be an integer of 1 or more."
  }
}

variable "region" {
  type        = string
  description = "(Optional) AWS region. Defaults to provider region."
  default     = null
}
