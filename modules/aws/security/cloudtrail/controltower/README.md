<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5.7 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.0.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | 6.53.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_filter_pattern"></a> [filter\_pattern](#module\_filter\_pattern) | ../../../_internal/cloudtrail_filter_pattern | n/a |
| <a name="module_security_service_disable"></a> [security\_service\_disable](#module\_security\_service\_disable) | ../../../_internal/security_service_disable_alarm | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_cloudwatch_log_metric_filter.cloudwatch_1](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_10](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_11](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_12](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_13](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_14](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_2](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_3](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_4](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_5](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_6](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_7](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_8](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.cloudwatch_9](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.console_login_failure](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_log_metric_filter.identity_center_login_failure](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_metric_filter) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_1](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_10](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_11](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_12](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_13](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_14](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_2](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_3](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_4](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_5](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_6](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_7](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_8](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.cloudwatch_9](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.console_login_failure](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.identity_center_login_failure](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_cloudwatch_metric_alarm.unauthorized_operation_burst](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_sns_topic.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic) | resource |
| [aws_sns_topic_subscription.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sns_topic_subscription) | resource |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_aws_sns_topic"></a> [aws\_sns\_topic](#input\_aws\_sns\_topic) | (Required) The resource of aws\_sns\_topic. | <pre>object(<br/>    {<br/>      # The name of the topic. Topic names must be made up of only uppercase and lowercase ASCII letters, numbers, underscores, and hyphens, and must be between 1 and 256 characters long. For a FIFO (first-in-first-out) topic, the name must end with the .fifo suffix. If omitted, Terraform will assign a random, unique name. Conflicts with name_prefix<br/>      name = string<br/>      # Creates a unique name beginning with the specified prefix. Conflicts with name<br/>      name_prefix = string<br/>      # The display name for the topic<br/>      display_name = string<br/>      # The fully-formed AWS policy as JSON. For more information about building AWS IAM policy documents with Terraform, see the AWS IAM Policy Document Guide.<br/>      delivery_policy = string<br/>      # The IAM role permitted to receive success feedback for this topic<br/>      application_success_feedback_role_arn = string<br/>      # Percentage of success to sample<br/>      application_success_feedback_sample_rate = string<br/>      # IAM role for failure feedback<br/>      application_failure_feedback_role_arn = string<br/>      # The IAM role permitted to receive success feedback for this topic<br/>      http_success_feedback_role_arn = string<br/>      # Percentage of success to sample<br/>      http_success_feedback_sample_rate = string<br/>      # IAM role for failure feedback<br/>      http_failure_feedback_role_arn = string<br/>      # The IAM role permitted to receive success feedback for this topic<br/>      lambda_success_feedback_role_arn = string<br/>      # Percentage of success to sample<br/>      lambda_success_feedback_sample_rate = string<br/>      # IAM role for failure feedback<br/>      lambda_failure_feedback_role_arn = string<br/>      # The fully-formed AWS policy as JSON. If omitted, the AWS default topic policy is used.<br/>      policy = optional(string)<br/>      # The IAM role permitted to receive success feedback for this topic<br/>      sqs_success_feedback_role_arn = string<br/>      # Percentage of success to sample<br/>      sqs_success_feedback_sample_rate = string<br/>      # IAM role for failure feedback<br/>      sqs_failure_feedback_role_arn = string<br/>    }<br/>  )</pre> | n/a | yes |
| <a name="input_aws_sns_topic_subscription"></a> [aws\_sns\_topic\_subscription](#input\_aws\_sns\_topic\_subscription) | (Required) The resource of aws\_sns\_topic\_subscription. | <pre>object(<br/>    {<br/>      # Endpoint to send data to. The contents vary with the protocol. See details below.<br/>      endpoint = string<br/>      # Protocol to use. Valid values are: sqs, sms, lambda, firehose, and application. Protocols email, email-json, http and https are also valid but partially supported. See details below.<br/>      protocol = string<br/>      # Integer indicating number of minutes to wait in retrying mode for fetching subscription arn before marking it as failure. Only applicable for http and https protocols. Default is 1.<br/>      confirmation_timeout_in_minutes = number<br/>      # JSON String with the delivery policy (retries, backoff, etc.) that will be used in the subscription - this only applies to HTTP/S subscriptions. Refer to the SNS docs for more details.<br/>      delivery_policy = string<br/>      # Whether the endpoint is capable of auto confirming subscription (e.g., PagerDuty). Default is false.<br/>      endpoint_auto_confirms = bool<br/>      # JSON String with the filter policy that will be used in the subscription to filter messages seen by the target resource. Refer to the SNS docs for more details.<br/>      filter_policy = string<br/>      # Whether to enable raw message delivery (the original message is directly passed, not wrapped in JSON with the original message in the message property). Default is false.<br/>      raw_message_delivery = string<br/>      # JSON String with the redrive policy that will be used in the subscription. Refer to the SNS docs for more details.<br/>      redrive_policy = string<br/>    }<br/>  )</pre> | n/a | yes |
| <a name="input_cloudtrail_log_group_name"></a> [cloudtrail\_log\_group\_name](#input\_cloudtrail\_log\_group\_name) | (Optional) CloudTrail log group name. | `string` | `"aws-controltower/CloudTrailLogs"` | no |
| <a name="input_cloudwatch_2_event_exclusions"></a> [cloudwatch\_2\_event\_exclusions](#input\_cloudwatch\_2\_event\_exclusions) | (Optional) Exclusions from CloudWatch.2 unauthorized API call detection. An event is excluded only when all the keys that are set (eventSource, eventName, userIdentity.arn) match; at least one key is required. An exclusion with only user\_identity\_arn ignores every event from that principal. Wildcards (*) are allowed in user\_identity\_arn. | <pre>list(object({<br/>    event_source      = optional(string)<br/>    event_name        = optional(string)<br/>    user_identity_arn = optional(string)<br/>  }))</pre> | `[]` | no |
| <a name="input_cloudwatch_4_event_exclusions"></a> [cloudwatch\_4\_event\_exclusions](#input\_cloudwatch\_4\_event\_exclusions) | (Optional) Exclusions from CloudWatch.4 IAM policy change detection. An event is excluded only when all the keys that are set (eventSource, eventName, userIdentity.arn, requestParameters.roleName) match; at least one key is required. Wildcards (*) are allowed. | <pre>list(object({<br/>    event_source      = optional(string)<br/>    event_name        = optional(string)<br/>    role_name         = optional(string)<br/>    user_identity_arn = optional(string)<br/>  }))</pre> | `[]` | no |
| <a name="input_cloudwatch_name_prefix"></a> [cloudwatch\_name\_prefix](#input\_cloudwatch\_name\_prefix) | (Required) CloudWatch Filter/Alarm name prefix. | `string` | n/a | yes |
| <a name="input_console_login_failure_threshold"></a> [console\_login\_failure\_threshold](#input\_console\_login\_failure\_threshold) | (Optional) Number of failed AWS Management Console sign-ins within 5 minutes that triggers the alarm. Defaults 5. | `number` | `5` | no |
| <a name="input_identity_center_login_failure_threshold"></a> [identity\_center\_login\_failure\_threshold](#input\_identity\_center\_login\_failure\_threshold) | (Optional) Number of failed IAM Identity Center sign-in credential verifications within 5 minutes that triggers the alarm. Defaults 10. | `number` | `10` | no |
| <a name="input_is_enabled"></a> [is\_enabled](#input\_is\_enabled) | (Optional) A boolean flag to enable/disable settings of CloudTrail. Defaults true. | `bool` | `true` | no |
| <a name="input_region"></a> [region](#input\_region) | (Optional) AWS region. Defaults to provider region. | `string` | `null` | no |
| <a name="input_sns_kms_master_key_id"></a> [sns\_kms\_master\_key\_id](#input\_sns\_kms\_master\_key\_id) | (Optional) The KMS master key. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | (Optional) Key-value map of resource tags. | `map(any)` | `null` | no |
| <a name="input_unauthorized_operation_burst_threshold"></a> [unauthorized\_operation\_burst\_threshold](#input\_unauthorized\_operation\_burst\_threshold) | (Optional) Number of UnauthorizedOperation/AccessDenied API errors (after cloudwatch\_2\_event\_exclusions) within 5 minutes that triggers the alarm. Defaults 100. | `number` | `100` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_sns_topic_arn"></a> [sns\_topic\_arn](#output\_sns\_topic\_arn) | The ARN of the SNS topic, as a more obvious property (clone of id) |
<!-- END_TF_DOCS -->
