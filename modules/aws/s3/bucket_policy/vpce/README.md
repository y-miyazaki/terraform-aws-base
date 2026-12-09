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
| [aws_s3_bucket_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_iam_policy_document.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |
| [aws_region.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/region) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_attach_bucket_policy"></a> [attach\_bucket\_policy](#input\_attach\_bucket\_policy) | (Optional) Controls if S3 bucket should have bucket policy attached (set to true to use value of policy as bucket policy). | `bool` | `false` | no |
| <a name="input_bucket"></a> [bucket](#input\_bucket) | (Required) The S3 bucket name. | `string` | n/a | yes |
| <a name="input_exempt_aws_services"></a> [exempt\_aws\_services](#input\_exempt\_aws\_services) | (Optional) Exempt AWS service principals (aws:PrincipalIsAWSService = true, e.g. log delivery) from the Deny so that they are not locked out. | `bool` | `true` | no |
| <a name="input_exempt_principal_arns"></a> [exempt\_principal\_arns](#input\_exempt\_principal\_arns) | (Optional) List of principal ARNs (wildcards allowed, e.g. administrator roles) exempt from the Deny. Set at least one to avoid locking out administrators from changing the bucket policy. | `list(string)` | `[]` | no |
| <a name="input_region"></a> [region](#input\_region) | (Optional) AWS region for the S3 bucket policy. If not set, uses the provider's default region. | `string` | `null` | no |
| <a name="input_vpce_ids"></a> [vpce\_ids](#input\_vpce\_ids) | (Required) List of VPC endpoint IDs (vpce-...) allowed to access the bucket. Requests whose aws:SourceVpce is not in this list are denied. | `list(string)` | n/a | yes |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_policy_json"></a> [policy\_json](#output\_policy\_json) | S3 bucket policy output as string. |
<!-- END_TF_DOCS -->
