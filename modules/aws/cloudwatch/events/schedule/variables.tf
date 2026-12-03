#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "aws_cloudwatch_event_rule" {
  type = object(
    {
      # (Required) The name of the rule. If omitted, Terraform will assign a random, unique name. Conflicts with name_prefix.
      name = string
      # (Optional) The scheduling expression. For example, cron(0 20 * * ? *) or rate(5 minutes). At least one of schedule_expression or event_pattern is required. Can only be used on the default event bus.
      schedule_expression = string
      # (Optional) The description of the rule.
      description = optional(string)
      # (Optional) Whether the rule should be enabled (defaults to ENABLED).
      state = string
    }
  )
  description = "(Required) Provides an EventBridge Rule resource."
}

variable "aws_cloudwatch_event_target" {
  type = object(
    {
      # (Optional) The event bus to associate with the rule. If you omit this, the default event bus is used.
      event_bus_name = optional(string)
      # (Optional) The unique target assignment ID. If missing, will generate a random, unique id.
      target_id = optional(string)
      # (Required) The Amazon Resource Name (ARN) associated of the target.
      arn = string
      # (Optional) Valid JSON text passed to the target. Conflicts with input_path and input_transformer.
      input = optional(string)
      # (Optional) The value of the JSONPath that is used for extracting part of the matched event when passing it to the target. Conflicts with input and input_transformer.
      input_path = optional(string)
      # (Optional) The Amazon Resource Name (ARN) of the IAM role to be used for this target when the rule is triggered. Required if ecs_target is used.
      role_arn = optional(string)
      # (Optional) Parameters used when you are using the rule to invoke Amazon EC2 Run Command. Documented below. A maximum of 5 are allowed.
      run_command_targets = optional(list(any))
      # (Optional) Parameters used when you are using the rule to invoke Amazon ECS Task. Documented below. A maximum of 1 are allowed.
      ecs_target = optional(list(any))
      # (Optional) Parameters used when you are using the rule to invoke an Amazon Batch Job. Documented below. A maximum of 1 are allowed.
      batch_target = optional(list(any))
      # (Optional) Parameters used when you are using the rule to invoke an Amazon Kinesis Stream. Documented below. A maximum of 1 are allowed.
      kinesis_target = optional(list(any))
      # (Optional) Parameters used when you are using the rule to invoke an Amazon SQS Queue. Documented below. A maximum of 1 are allowed.
      sqs_target = optional(list(any))
      # (Optional) Parameters used when you are providing a custom input to a target based on certain event data. Conflicts with input and input_path.
      input_transformer = optional(list(any))
      # (Optional) Parameters used when you are providing retry policies. Documented below. A maximum of 1 are allowed.
      retry_policy = optional(list(any))
      # (Optional) Parameters used when you are providing a dead letter config. Documented below. A maximum of 1 are allowed.
      dead_letter_config = optional(list(any))
    }
  )
  description = "(Required) Provides an EventBridge Target resource."
}

variable "tags" {
  type        = map(any)
  description = "(Optional) tags - (Optional) A mapping of tags to assign to the resource."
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
