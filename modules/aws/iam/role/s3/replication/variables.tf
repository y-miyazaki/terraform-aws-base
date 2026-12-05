#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "aws_iam_role" {
  type = object(
    {
      # Description of the IAM policy.
      description = optional(string)
      # Friendly name of the role. If omitted, Terraform will assign a random, unique name. See IAM Identifiers for more information.
      name = string
      # Path to the role. See IAM Identifiers for more information.
      path = optional(string)
    }
  )
  description = "(Optional) Provides an IAM role."
  default = {
    description = "IAM role for S3 replication."
    name        = "s3-replication-role"
    path        = "/"
  }
}

variable "aws_iam_policy" {
  type = object(
    {
      # Description of the IAM policy.
      description = optional(string)
      # The name of the policy. If omitted, Terraform will assign a random, unique name.
      name = string
      # Path in which to create the policy. See IAM Identifiers for more information.
      path = optional(string)
    }
  )
  description = "(Optional) Provides an IAM policy."
  default = {
    description = "IAM policy for S3 replication."
    name        = "s3-replication-policy"
    path        = "/"
  }
}

variable "tags" {
  type        = map(any)
  description = "(Optional) A mapping of tags to assign to the resource."
  default     = null
}

variable "region" {
  type        = string
  description = "(Optional) AWS region. Accepted for a uniform module interface; this module manages only global resources (IAM), so the value is not used."
  default     = null
}

variable "destination_bucket_arns" {
  type        = list(string)
  description = "(Required) ARNs of the destination buckets that receive replicated objects."
}

variable "destination_kms_key_arns" {
  type        = list(string)
  description = "(Optional) ARNs of KMS keys that encrypt replicated objects in the destination buckets."
  default     = []
}

variable "source_bucket_arns" {
  type        = list(string)
  description = "(Required) ARNs of the source buckets that are replicated."
}

variable "source_kms_key_arns" {
  type        = list(string)
  description = "(Optional) ARNs of KMS keys that encrypt objects in the source buckets."
  default     = []
}
