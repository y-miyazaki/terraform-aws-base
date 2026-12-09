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

variable "exempt_aws_services" {
  type        = bool
  description = "(Optional) Exempt AWS service principals (aws:PrincipalIsAWSService = true, e.g. log delivery) from the Deny so that they are not locked out."
  default     = true
}

variable "exempt_principal_arns" {
  type        = list(string)
  description = "(Optional) List of principal ARNs (wildcards allowed, e.g. administrator roles) exempt from the Deny. Set at least one to avoid locking out administrators from changing the bucket policy."
  default     = []
}

variable "vpce_ids" {
  type        = list(string)
  description = "(Required) List of VPC endpoint IDs (vpce-...) allowed to access the bucket. Requests whose aws:SourceVpce is not in this list are denied."

  validation {
    condition     = length(var.vpce_ids) > 0 && alltrue([for id in var.vpce_ids : can(regex("^vpce-", id))])
    error_message = "vpce_ids must be a non-empty list and each value must start with \"vpce-\"."
  }
}

variable "region" {
  type        = string
  description = "(Optional) AWS region for the S3 bucket policy. If not set, uses the provider's default region."
  default     = null
}
