#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "is_enabled" {
  type        = bool
  description = "(Optional) A boolean flag to enable/disable settings of Compute Optimizer. Defaults true."
  default     = true
}

variable "region" {
  type        = string
  description = "(Optional) AWS region passed to the AWS CLI (--region) when enabling Compute Optimizer enrollment. Defaults to the provider region. The destroy-time call uses the AWS CLI default region."
  default     = null
}
