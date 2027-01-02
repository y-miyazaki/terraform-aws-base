<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5.7 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.53.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.53.0, < 7.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_dynamodb_table_requests"></a> [dynamodb\_table\_requests](#module\_dynamodb\_table\_requests) | terraform-aws-modules/dynamodb-table/aws | 5.5.3 |
| <a name="module_lambda_jit_access"></a> [lambda\_jit\_access](#module\_lambda\_jit\_access) | terraform-aws-modules/lambda/aws | 8.13.4 |
| <a name="module_step_functions"></a> [step\_functions](#module\_step\_functions) | terraform-aws-modules/step-functions/aws | 5.1.1 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_api_gateway_deployment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_deployment) | resource |
| [aws_api_gateway_integration.slack_commands](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_integration) | resource |
| [aws_api_gateway_integration.slack_interactions](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_integration) | resource |
| [aws_api_gateway_integration.workflow_request](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_integration) | resource |
| [aws_api_gateway_method.slack_commands](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_method) | resource |
| [aws_api_gateway_method.slack_interactions](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_method) | resource |
| [aws_api_gateway_method.workflow_request](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_method) | resource |
| [aws_api_gateway_method_settings.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_method_settings) | resource |
| [aws_api_gateway_resource.slack](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_resource) | resource |
| [aws_api_gateway_resource.slack_commands](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_resource) | resource |
| [aws_api_gateway_resource.slack_interactions](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_resource) | resource |
| [aws_api_gateway_resource.workflow](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_resource) | resource |
| [aws_api_gateway_resource.workflow_request](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_resource) | resource |
| [aws_api_gateway_rest_api.slack](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_rest_api) | resource |
| [aws_api_gateway_stage.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/api_gateway_stage) | resource |
| [aws_cloudwatch_log_group.api_gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_log_group) | resource |
| [aws_cloudwatch_metric_alarm.dlq_messages](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudwatch_metric_alarm) | resource |
| [aws_iam_policy.lambda](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_iam_policy.scheduler](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_iam_policy.sfn](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_iam_role.lambda](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.scheduler](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role.sfn](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.lambda](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.lambda_vpc](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.scheduler](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_iam_role_policy_attachment.sfn](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_lambda_permission.api_gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lambda_permission) | resource |
| [aws_scheduler_schedule.cleanup](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/scheduler_schedule) | resource |
| [aws_sqs_queue.dlq](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/sqs_queue) | resource |
| [aws_ssm_parameter.approver_channel](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter) | resource |
| [aws_ssm_parameter.profiles](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter) | resource |
| [aws_ssm_parameter.state_machine_arn](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter) | resource |
| [aws_ssm_parameter.user_mapping](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter) | resource |
| [aws_wafv2_web_acl_association.api_gateway](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl_association) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_iam_policy_document.lambda](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.scheduler](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_iam_policy_document.sfn](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |
| [aws_ssoadmin_instances.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ssoadmin_instances) | data source |
| [aws_ssoadmin_permission_set.profiles](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ssoadmin_permission_set) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_cleanup_schedule_expression"></a> [cleanup\_schedule\_expression](#input\_cleanup\_schedule\_expression) | (Optional) EventBridge schedule expression for the cleanup checker. | `string` | `"rate(15 minutes)"` | no |
| <a name="input_dlq_alarm_actions"></a> [dlq\_alarm\_actions](#input\_dlq\_alarm\_actions) | (Optional) ARNs (for example SNS topics) notified when the DLQ alarm enters ALARM state. When the topic is encrypted with a customer managed key, the key policy must allow cloudwatch.amazonaws.com to kms:Decrypt and kms:GenerateDataKey*. | `list(string)` | `[]` | no |
| <a name="input_dlq_ok_actions"></a> [dlq\_ok\_actions](#input\_dlq\_ok\_actions) | (Optional) ARNs (for example SNS topics) notified when the DLQ alarm returns to OK state. | `list(string)` | `[]` | no |
| <a name="input_kms_key_arn"></a> [kms\_key\_arn](#input\_kms\_key\_arn) | (Optional) KMS key ARN for encrypting CloudWatch Logs, DynamoDB, SQS, SNS and the Step Functions state machine. | `string` | `null` | no |
| <a name="input_lambda_log_retention_days"></a> [lambda\_log\_retention\_days](#input\_lambda\_log\_retention\_days) | (Optional) CloudWatch Logs retention in days for Lambda functions. | `number` | `30` | no |
| <a name="input_lambda_memory_size"></a> [lambda\_memory\_size](#input\_lambda\_memory\_size) | (Optional) Memory size in MB for Lambda functions. | `number` | `128` | no |
| <a name="input_lambda_timeout"></a> [lambda\_timeout](#input\_lambda\_timeout) | (Optional) Timeout in seconds for Lambda functions. | `number` | `300` | no |
| <a name="input_lambda_zip_base_path"></a> [lambda\_zip\_base\_path](#input\_lambda\_zip\_base\_path) | (Required) Base path to Lambda zip files (e.g., ../../lambda/outputs). | `string` | n/a | yes |
| <a name="input_name_prefix"></a> [name\_prefix](#input\_name\_prefix) | (Required) Prefix for all resource names. | `string` | n/a | yes |
| <a name="input_profiles"></a> [profiles](#input\_profiles) | (Required) Map of JIT access profiles. Key is the profile name. | <pre>map(object({<br/>    # (Required) AWS account ID for the permission set assignment.<br/>    account_id = string<br/>    # (Required) Permission Set name to assign (resolved to its ARN via data source).<br/>    permission_set_name = string<br/>    # (Required) Maximum allowed duration in minutes.<br/>    max_duration_minutes = number<br/>    # (Required) List of Slack user IDs who can approve requests for this profile.<br/>    approvers = list(string)<br/>    # (Optional) Human-readable description of this profile.<br/>    description = optional(string, "")<br/>  }))</pre> | n/a | yes |
| <a name="input_region"></a> [region](#input\_region) | (Optional) AWS region. Defaults to provider region. | `string` | `null` | no |
| <a name="input_slack"></a> [slack](#input\_slack) | (Required) Slack App credentials and configuration. | <pre>object({<br/>    # (Required) Slack channel ID for approval notifications.<br/>    approver_channel_id = string<br/>    # (Required) ARN of the Secrets Manager secret (same Region as the Lambda function) that holds the Slack bot OAuth token (JSON key bot_token) and the<br/>    # signing secret for request verification (JSON key signing_secret). The Lambda function reads it at run time; the execution role gets secretsmanager:GetSecretValue on it.<br/>    secret_arn = string<br/>    # (Optional) Slack User ID → Identity Center User ID mapping. Required only for users whose Slack email does not match Identity Center UserName.<br/>    user_mappings = optional(map(string), {})<br/>    # (Optional) Whether to create the /workflow/request endpoint for Slack Workflow Builder webhooks. The shared secret (x-workflow-secret header) is not a variable: the Lambda function reads it<br/>    # at run time from the Slack secret (JSON key workflow_secret, secret_arn). Requires a Lambda build that reads it from the secret; see the module README. Default false.<br/>    workflow_enabled = optional(bool, false)<br/>  })</pre> | n/a | yes |
| <a name="input_ssm_parameter_prefix"></a> [ssm\_parameter\_prefix](#input\_ssm\_parameter\_prefix) | (Optional) SSM Parameter Store prefix for JIT access configuration. | `string` | `"/jit-access"` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | (Optional) A mapping of tags to assign to the resource. | `map(any)` | `null` | no |
| <a name="input_timezone"></a> [timezone](#input\_timezone) | (Optional) Timezone for Lambda functions (TZ environment variable). | `string` | `"UTC"` | no |
| <a name="input_vpc_config"></a> [vpc\_config](#input\_vpc\_config) | (Optional) VPC configuration for Lambda functions. Set to null to disable VPC. | <pre>object({<br/>    # (Required) List of subnet IDs for Lambda VPC configuration.<br/>    subnet_ids = list(string)<br/>    # (Required) List of security group IDs for Lambda VPC configuration.<br/>    security_group_ids = list(string)<br/>  })</pre> | `null` | no |
| <a name="input_waf_enabled"></a> [waf\_enabled](#input\_waf\_enabled) | (Optional) Whether to associate a WAFv2 Web ACL with the API Gateway stage. | `bool` | `false` | no |
| <a name="input_waf_web_acl_arn"></a> [waf\_web\_acl\_arn](#input\_waf\_web\_acl\_arn) | (Optional) ARN of the WAFv2 Web ACL to associate with the API Gateway stage. Required when waf\_enabled is true. | `string` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_api_gateway_endpoint"></a> [api\_gateway\_endpoint](#output\_api\_gateway\_endpoint) | The API Gateway endpoint URL for Slack webhook configuration |
| <a name="output_dlq_arn"></a> [dlq\_arn](#output\_dlq\_arn) | The ARN of the Dead Letter Queue for revoke failures |
| <a name="output_dlq_url"></a> [dlq\_url](#output\_dlq\_url) | The URL of the Dead Letter Queue |
| <a name="output_dynamodb_table_arn"></a> [dynamodb\_table\_arn](#output\_dynamodb\_table\_arn) | The ARN of the DynamoDB requests table |
| <a name="output_dynamodb_table_name"></a> [dynamodb\_table\_name](#output\_dynamodb\_table\_name) | The name of the DynamoDB requests table |
| <a name="output_lambda_function_arn"></a> [lambda\_function\_arn](#output\_lambda\_function\_arn) | The ARN of the JIT Access Lambda function |
| <a name="output_lambda_function_name"></a> [lambda\_function\_name](#output\_lambda\_function\_name) | The name of the JIT Access Lambda function |
| <a name="output_lambda_role_arn"></a> [lambda\_role\_arn](#output\_lambda\_role\_arn) | The ARN of the Lambda execution IAM role |
| <a name="output_slack_app_manifest"></a> [slack\_app\_manifest](#output\_slack\_app\_manifest) | Slack App Manifest YAML for app registration. Copy to Slack App settings. |
| <a name="output_state_machine_arn"></a> [state\_machine\_arn](#output\_state\_machine\_arn) | The ARN of the Step Functions state machine |
<!-- END_TF_DOCS -->

## Workflow Builder shared secret (Lambda-side change required)

`slack.workflow_enabled` (default `false`) only creates the `/workflow/request` API Gateway resources. The shared secret is not a Terraform variable and is not a Lambda environment variable (`WORKFLOW_SECRET` was removed). The caller stores it in the Slack secret (`slack.secret_arn`) as JSON key `workflow_secret`, next to `bot_token` and `signing_secret`.

Required Lambda-side change (the Lambda sources live in another repository): read `workflow_secret` at run time from the secret in `SLACK_SECRET_ARN` and compare it with the `x-workflow-secret` request header, instead of reading the `WORKFLOW_SECRET` environment variable. Do not set `workflow_enabled = true` before the deployed Lambda build does this; otherwise `/workflow/request` cannot authenticate requests.
