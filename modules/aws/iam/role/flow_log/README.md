<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.5.7 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.0.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.0.0, < 7.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_iam_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_policy) | resource |
| [aws_iam_role.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role) | resource |
| [aws_iam_role_policy_attachment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/iam_role_policy_attachment) | resource |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_aws_iam_policy"></a> [aws\_iam\_policy](#input\_aws\_iam\_policy) | (Optional) Provides an IAM policy. | <pre>object(<br/>    {<br/>      # Description of the IAM policy.<br/>      description = optional(string)<br/>      # The name of the policy. If omitted, Terraform will assign a random, unique name.<br/>      name = string<br/>      # Path in which to create the policy. See IAM Identifiers for more information.<br/>      path = optional(string)<br/>    }<br/>  )</pre> | <pre>{<br/>  "description": "IAM policy for Flow log.",<br/>  "name": "vpc-flow-logs-policy",<br/>  "path": "/"<br/>}</pre> | no |
| <a name="input_aws_iam_role"></a> [aws\_iam\_role](#input\_aws\_iam\_role) | (Optional) Provides an IAM role. | <pre>object(<br/>    {<br/>      # Description of the role.<br/>      description = optional(string)<br/>      # Friendly name of the role. If omitted, Terraform will assign a random, unique name. See IAM Identifiers for more information.<br/>      name = string<br/>      # Path to the role. See IAM Identifiers for more information.<br/>      path = optional(string)<br/>    }<br/>  )</pre> | <pre>{<br/>  "description": "IAM role for Flow log.",<br/>  "name": "vpc-flow-logs-role",<br/>  "path": "/"<br/>}</pre> | no |
| <a name="input_log_group_arns"></a> [log\_group\_arns](#input\_log\_group\_arns) | (Optional) ARNs of CloudWatch Logs log groups (and streams, e.g. arn:...:log-group:name:*) the flow log role may write to. The default wildcard keeps the previous behavior; set specific ARNs to apply least privilege. | `list(string)` | <pre>[<br/>  "*"<br/>]</pre> | no |
| <a name="input_region"></a> [region](#input\_region) | (Optional) AWS region. Accepted for a uniform module interface; this module manages only global resources (IAM), so the value is not used. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | (Optional) A mapping of tags to assign to the resource. | `map(any)` | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_arn"></a> [arn](#output\_arn) | Amazon Resource Name (ARN) specifying the role. |
| <a name="output_name"></a> [name](#output\_name) | Name of the role. |
<!-- END_TF_DOCS -->
