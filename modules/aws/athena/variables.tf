#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "is_enabled" {
  type        = bool
  description = "(Optional) Whether to create Athena resources. Set to false to disable the entire module."
  default     = true
}

variable "name_prefix" {
  type        = string
  description = "(Optional) Name prefix of all resources."
  default     = ""
}

variable "workgroup_name" {
  type        = string
  description = "(Required) Name of the workgroup."
}

variable "workgroup_configuration" {
  type = object({
    # (Optional) Integer for the upper data usage limit (cutoff) for the amount of bytes a single query in a workgroup is allowed to scan.
    bytes_scanned_cutoff_per_query = optional(number)
    # (Optional) Boolean whether the settings for the workgroup override client-side settings.
    enforce_workgroup_configuration = optional(bool, true)
    # (Optional) Athena engine version blocks. Maximum 1 entry.
    engine_version = optional(list(object({
      selected_engine_version = optional(string)
    })), [])
    # (Optional) Boolean whether Amazon CloudWatch metrics are enabled for the workgroup.
    publish_cloudwatch_metrics_enabled = optional(bool, true)
    # (Optional) Boolean whether Amazon S3 Requester Pays is enabled for the workgroup.
    requester_pays_enabled = optional(bool)
    # (Optional) Query result settings.
    result_configuration = optional(object({
      acl_configuration = optional(object({
        s3_acl_option = string
      }))
      encryption_configuration = optional(object({
        encryption_option = optional(string)
        kms_key           = optional(string)
      }), {})
      expected_bucket_owner = optional(string)
      output_location       = optional(string)
    }), {})
  })
  description = "(Optional) Configuration block with various settings for the workgroup. result_configuration.encryption_configuration accepts encryption_option and kms_key (KMS key ARN, required for SSE_KMS and CSE_KMS)."
  default     = {}
}

variable "workgroup_description" {
  type        = string
  description = "(Optional) Description of the workgroup."
  default     = null
}

variable "workgroup_state" {
  type        = string
  description = "(Optional) State of the workgroup. Valid values are DISABLED or ENABLED. Defaults to ENABLED."
  default     = "ENABLED"
}

variable "database_bucket" {
  type        = string
  description = "(Required) Name of S3 bucket to save the results of the query execution."
}

variable "database_name" {
  type        = string
  description = "(Required) Name of the database to create."
}

variable "database_acl_configuration" {
  type        = any
  description = "(Optional) That an Amazon S3 canned ACL should be set to control ownership of stored query results. See ACL Configuration below."
  default     = {}
}

variable "database_comment" {
  type        = string
  description = "(Optional) Description of the database."
  default     = null
}

variable "database_encryption_configuration" {
  type = object({
    encryption_option = optional(string)
    kms_key           = optional(string)
  })
  description = "(Optional) Encryption key block AWS Athena uses to decrypt the data in S3, such as an AWS Key Management Service (AWS KMS) key. encryption_option is SSE_S3, SSE_KMS or CSE_KMS; kms_key is the KMS key ARN (required for SSE_KMS and CSE_KMS). The block is omitted when encryption_option is null."
  default     = {}
}

variable "database_expected_bucket_owner" {
  type        = string
  description = "(Optional) AWS account ID that you expect to be the owner of the Amazon S3 bucket."
  default     = null
}

variable "database_properties" {
  type        = any
  description = "(Optional) Key-value map of custom metadata properties for the database definition."
  default     = null
}

variable "enabled_cloudfront" {
  type        = bool
  description = "(Optional) To check CloudFront logs with Athena, specify true."
  default     = false
}

variable "cloudfront_table_name" {
  type        = string
  description = "(Optional) Specify the name of the CloudFront table to be created in Athena."
  default     = "cloudfront_logs"
}

variable "cloudfront_log_bucket" {
  type        = string
  description = "(Required) Specify the bucket where the CloudFront logs are located. s3://{bucket name}/{bucket prefix}"
}

variable "enabled_ses" {
  type        = bool
  description = "(Optional) To check SES logs with Athena, specify true."
  default     = false
}

variable "ses_table_name" {
  type        = string
  description = "(Optional) Specify the name of the SES table to be created in Athena."
  default     = "ses_logs"
}

variable "ses_log_bucket" {
  type        = string
  description = "(Required) Specify the bucket where the SES logs are located. s3://{bucket name}/{bucket prefix}"
}

variable "tags" {
  type        = map(any)
  description = "(Optional) Key-value map of resource tags for the workgroup. If configured with a provider default_tags configuration block present, tags with matching keys will overwrite those defined at the provider-level."
  default     = null
}

variable "region" {
  type        = string
  description = "(Optional) AWS region. Defaults to provider region."
  default     = null
}
