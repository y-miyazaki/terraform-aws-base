#--------------------------------------------------------------
# module variables
#--------------------------------------------------------------
variable "aws_iam_role" {
  type = object(
    {
      # Description of the role.
      description = optional(string)
      # Friendly name of the role. If omitted, Terraform will assign a random, unique name. See IAM Identifiers for more information.
      name = string
      # Path to the role. See IAM Identifiers for more information.
      path = optional(string)
    }
  )
  description = "(Optional) Provides an IAM role."
  default = {
    description = "IAM role for Flow log."
    name        = "vpc-flow-logs-role"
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
    description = "IAM policy for Flow log."
    name        = "vpc-flow-logs-policy"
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

variable "log_group_arns" {
  type        = list(string)
  description = "(Optional) ARNs of CloudWatch Logs log groups (and streams, e.g. arn:...:log-group:name:*) the flow log role may write to. The default wildcard keeps the previous behavior; set specific ARNs to apply least privilege."
  default     = ["*"]
}
