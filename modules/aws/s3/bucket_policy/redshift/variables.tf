#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "attach_bucket_policy" {
  type        = bool
  description = "(Optional) Controls if S3 bucket should have bucket policy attached (set to true to use value of policy as bucket policy)."
  default     = false
}

variable "bucket" {
  type        = string
  description = "(Required) The S3 bucket name."
}

variable "region" {
  type        = string
  description = "(Optional) AWS region for the S3 bucket policy. If not set, uses the provider's default region."
  default     = null
}

variable "source_account_ids" {
  type        = list(string)
  description = "(Optional) Additional AWS account IDs whose Redshift clusters may write to the bucket (e.g. cross-account audit logging). The current account is always allowed."
  default     = []
}
