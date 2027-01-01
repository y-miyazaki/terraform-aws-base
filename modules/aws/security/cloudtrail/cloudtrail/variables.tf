#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "is_enabled" {
  type        = bool
  description = "(Optional) A boolean flag to enable/disable settings of CloudTrail. Defaults true."
  default     = true
}

variable "is_s3_enabled" {
  type        = bool
  description = "(Optional) A boolean flag to enable/disable S3 Bucket. Defaults false."
  default     = false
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

variable "aws_cloudwatch_log_group" {
  type = object(
    {
      # The name of the log group. If omitted, Terraform will assign a random, unique name.
      name = string
      # Specifies the number of days you want to retain log events in the specified log group. Possible values are: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653, and 0. If you select 0, the events in the log group are always retained and never expire.
      retention_in_days = number
      # The ARN of the KMS Key to use when encrypting log data.
      kms_key_id = optional(string)
    }
  )
  description = "(Required) The resource of aws_cloudwatch_log_group."
}

variable "aws_iam_role" {
  type = object(
    {
      # Description of the role.
      description = optional(string)
      # Friendly name of the role. If omitted, Terraform will assign a random, unique name. See IAM Identifiers for more information.
      name = string
      # Path to the role. See IAM Identifiers for more information.
      path = optional(string)
    }
  )
  description = "(Optional) The resource of aws_iam_role."
  default = {
    description = "IAM role for CloudTrail."
    name        = "security-cloudtrail-role"
    path        = "/"
  }
}

variable "aws_iam_policy" {
  type = object(
    {
      # Description of the IAM policy.
      description = optional(string)
      # Friendly name of the role. If omitted, Terraform will assign a random, unique name. See IAM Identifiers for more information.
      name = string
      # Path to the role. See IAM Identifiers for more information.
      path = optional(string)
    }
  )
  description = "(Optional) The resource of aws_iam_policy."
  default = {
    description = "IAM policy for CloudTrail."
    name        = "security-cloudtrail-policy"
    path        = "/"
  }
}

variable "s3_bucket" {
  type = object(
    {
      # (Optional, Forces new resource) The name of the bucket. If omitted, Terraform will assign a random, unique name. Must be lowercase and less than or equal to 63 characters in length. A full list of bucket naming rules may be found here.
      bucket                               = string
      lifecycle_rule                       = list(any)
      logging                              = any
      server_side_encryption_configuration = any
      versioning                           = any
    }
  )
  description = "(Optional) If you have a new S3 to create, please specify this one. It is exclusive to the variable:aws_s3_bucket_existing."
  default = {
    bucket                               = "s3-cloudtrail"
    lifecycle_rule                       = []
    logging                              = null
    server_side_encryption_configuration = {}
    versioning                           = {}
  }
}

variable "aws_s3_bucket_existing" {
  type = object(
    {
      # The name of the bucket. If omitted, Terraform will assign a random, unique name. Must be less than or equal to 63 characters in length.
      bucket_id = string
      # The S3 bucket arn
      bucket_arn = string
    }
  )
  description = "(Optional) If you have an S3 that already exists, please specify this one. It is exclusive to the variable:s3_bucket."
  default     = null
}

variable "aws_cloudtrail" {
  type = object(
    {
      # Name of the trail.
      name = string
      # Enables logging for the trail. Defaults to true. Setting this to false will pause logging.
      enable_logging = bool
      # Whether the trail is publishing events from global services such as IAM to the log files. Defaults to true.
      include_global_service_events = bool
      # Whether the trail is created in the current region or in all regions. Defaults to false.
      is_multi_region_trail = bool
      # Whether the trail is an AWS Organizations trail. Organization trails log events for the master account and all member accounts. Can only be created in the organization master account. Defaults to false.
      is_organization_trail = bool
      # Enables logging for the trail. Defaults to true. Setting this to false will pause logging.
      enable_log_file_validation = bool
      # Configuration block of an event selector for enabling data event logging. See details below. Please note the CloudTrail limits when configuring these.
      event_selector = list(any)
      # Configuration block for identifying unusual operational activity. See details below.
      insight_selector = list(any)
      # S3 key prefix that follows the name of the bucket you have designated for log file delivery.
      s3_key_prefix = optional(string)
      # Name of the Amazon SNS topic defined for notification of log file delivery.
      sns_topic_name = optional(string)
    }
  )
  description = "(Optional) The resource of aws_cloudtrail."
  default = {
    name                          = "cloudtrail"
    enable_logging                = true
    include_global_service_events = true
    is_multi_region_trail         = true
    is_organization_trail         = false
    enable_log_file_validation    = true
    event_selector = [
      {
        read_write_type           = "All"
        include_management_events = true
        data_resource = [
          {
            type   = "AWS::S3::Object"
            values = ["arn:aws:s3:::"]
          }
        ]
      }
    ]
    insight_selector = [
      {
        insight_type = "ApiCallRateInsight"
      }
    ]
  }
}

variable "cloudwatch_name_prefix" {
  type        = string
  description = "(Required) CloudWatch Filter/Alarm name prefix."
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

variable "account_id" {
  type        = string
  description = "(Required) AWS account ID for member account."
}

variable "region" {
  type        = string
  description = "(Optional) The region name. Defaults to provider region."
  default     = null
}

variable "cloudtrail_kms_master_key_id" {
  type        = string
  description = "(Optional) The KMS key ARN for CloudTrail log file encryption (the aws_cloudtrail kms_key_id argument takes an ARN). Strongly recommended: when null the log files are only encrypted with SSE-S3. The key policy must allow cloudtrail.amazonaws.com (kms:GenerateDataKey*, kms:DescribeKey)."
  default     = null
}

variable "sns_kms_master_key_id" {
  type        = string
  description = "(Optional) The KMS master key for SNS."
  default     = null
}

variable "tags" {
  type        = map(any)
  description = "(Optional) Key-value map of resource tags."
  default     = null
}

variable "s3_object_ownership" {
  type        = string
  description = "(Optional) Object ownership of the S3 bucket created by this module (only when is_s3_enabled is true). Defaults to BucketOwnerEnforced (ACLs disabled); use ObjectWriter only to keep an existing bucket's ACL-based ownership unchanged."
  default     = "BucketOwnerEnforced"

  validation {
    condition     = contains(["BucketOwnerEnforced", "BucketOwnerPreferred", "ObjectWriter"], var.s3_object_ownership)
    error_message = "s3_object_ownership must be one of BucketOwnerEnforced, BucketOwnerPreferred, ObjectWriter."
  }
}
