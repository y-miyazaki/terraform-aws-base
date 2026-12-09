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
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_athena_database.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/athena_database) | resource |
| [aws_athena_named_query.cloudfront_query_1week_error](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/athena_named_query) | resource |
| [aws_athena_named_query.ses_query_bounce_all_1week](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/athena_named_query) | resource |
| [aws_athena_named_query.ses_query_bounce_hard_1week](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/athena_named_query) | resource |
| [aws_athena_named_query.ses_query_bounce_soft_1week](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/athena_named_query) | resource |
| [aws_athena_workgroup.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/athena_workgroup) | resource |
| [terraform_data.cloudfront_create_table](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [terraform_data.ses_create_table](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [terraform_data.ses_create_view](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_cloudfront_log_bucket"></a> [cloudfront\_log\_bucket](#input\_cloudfront\_log\_bucket) | (Required) Specify the bucket where the CloudFront logs are located. s3://{bucket name}/{bucket prefix} | `string` | n/a | yes |
| <a name="input_cloudfront_table_name"></a> [cloudfront\_table\_name](#input\_cloudfront\_table\_name) | (Optional) Specify the name of the CloudFront table to be created in Athena. | `string` | `"cloudfront_logs"` | no |
| <a name="input_database_acl_configuration"></a> [database\_acl\_configuration](#input\_database\_acl\_configuration) | (Optional) That an Amazon S3 canned ACL should be set to control ownership of stored query results. See ACL Configuration below. | `any` | `{}` | no |
| <a name="input_database_bucket"></a> [database\_bucket](#input\_database\_bucket) | (Required) Name of S3 bucket to save the results of the query execution. | `string` | n/a | yes |
| <a name="input_database_comment"></a> [database\_comment](#input\_database\_comment) | (Optional) Description of the database. | `string` | `null` | no |
| <a name="input_database_encryption_configuration"></a> [database\_encryption\_configuration](#input\_database\_encryption\_configuration) | (Optional) Encryption key block AWS Athena uses to decrypt the data in S3, such as an AWS Key Management Service (AWS KMS) key. encryption\_option is SSE\_S3, SSE\_KMS or CSE\_KMS; kms\_key is the KMS key ARN (required for SSE\_KMS and CSE\_KMS). The block is omitted when encryption\_option is null. | <pre>object({<br/>    encryption_option = optional(string)<br/>    kms_key           = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_database_expected_bucket_owner"></a> [database\_expected\_bucket\_owner](#input\_database\_expected\_bucket\_owner) | (Optional) AWS account ID that you expect to be the owner of the Amazon S3 bucket. | `string` | `null` | no |
| <a name="input_database_name"></a> [database\_name](#input\_database\_name) | (Required) Name of the database to create. | `string` | n/a | yes |
| <a name="input_database_properties"></a> [database\_properties](#input\_database\_properties) | (Optional) Key-value map of custom metadata properties for the database definition. | `any` | `null` | no |
| <a name="input_enabled_cloudfront"></a> [enabled\_cloudfront](#input\_enabled\_cloudfront) | (Optional) To check CloudFront logs with Athena, specify true. | `bool` | `false` | no |
| <a name="input_enabled_ses"></a> [enabled\_ses](#input\_enabled\_ses) | (Optional) To check SES logs with Athena, specify true. | `bool` | `false` | no |
| <a name="input_is_enabled"></a> [is\_enabled](#input\_is\_enabled) | (Optional) Whether to create Athena resources. Set to false to disable the entire module. | `bool` | `true` | no |
| <a name="input_name_prefix"></a> [name\_prefix](#input\_name\_prefix) | (Optional) Name prefix of all resources. | `string` | `""` | no |
| <a name="input_region"></a> [region](#input\_region) | (Optional) AWS region. Defaults to provider region. | `string` | `null` | no |
| <a name="input_ses_log_bucket"></a> [ses\_log\_bucket](#input\_ses\_log\_bucket) | (Required) Specify the bucket where the SES logs are located. s3://{bucket name}/{bucket prefix} | `string` | n/a | yes |
| <a name="input_ses_table_name"></a> [ses\_table\_name](#input\_ses\_table\_name) | (Optional) Specify the name of the SES table to be created in Athena. | `string` | `"ses_logs"` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | (Optional) Key-value map of resource tags for the workgroup. If configured with a provider default\_tags configuration block present, tags with matching keys will overwrite those defined at the provider-level. | `map(any)` | `null` | no |
| <a name="input_workgroup_configuration"></a> [workgroup\_configuration](#input\_workgroup\_configuration) | (Optional) Configuration block with various settings for the workgroup. result\_configuration.encryption\_configuration accepts encryption\_option and kms\_key (KMS key ARN, required for SSE\_KMS and CSE\_KMS). | <pre>object({<br/>    # (Optional) Integer for the upper data usage limit (cutoff) for the amount of bytes a single query in a workgroup is allowed to scan.<br/>    bytes_scanned_cutoff_per_query = optional(number)<br/>    # (Optional) Boolean whether the settings for the workgroup override client-side settings.<br/>    enforce_workgroup_configuration = optional(bool, true)<br/>    # (Optional) Athena engine version blocks. Maximum 1 entry.<br/>    engine_version = optional(list(object({<br/>      selected_engine_version = optional(string)<br/>    })), [])<br/>    # (Optional) Boolean whether Amazon CloudWatch metrics are enabled for the workgroup.<br/>    publish_cloudwatch_metrics_enabled = optional(bool, true)<br/>    # (Optional) Boolean whether Amazon S3 Requester Pays is enabled for the workgroup.<br/>    requester_pays_enabled = optional(bool)<br/>    # (Optional) Query result settings.<br/>    result_configuration = optional(object({<br/>      acl_configuration = optional(object({<br/>        s3_acl_option = string<br/>      }))<br/>      encryption_configuration = optional(object({<br/>        encryption_option = optional(string)<br/>        kms_key           = optional(string)<br/>      }), {})<br/>      expected_bucket_owner = optional(string)<br/>      output_location       = optional(string)<br/>    }), {})<br/>  })</pre> | `{}` | no |
| <a name="input_workgroup_description"></a> [workgroup\_description](#input\_workgroup\_description) | (Optional) Description of the workgroup. | `string` | `null` | no |
| <a name="input_workgroup_name"></a> [workgroup\_name](#input\_workgroup\_name) | (Required) Name of the workgroup. | `string` | n/a | yes |
| <a name="input_workgroup_state"></a> [workgroup\_state](#input\_workgroup\_state) | (Optional) State of the workgroup. Valid values are DISABLED or ENABLED. Defaults to ENABLED. | `string` | `"ENABLED"` | no |

## Outputs

No outputs.
<!-- END_TF_DOCS -->
