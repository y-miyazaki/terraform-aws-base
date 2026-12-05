variable "is_enabled" {
  type        = bool
  description = "(Optional) Whether to create IAM resources. Set to false to disable the entire module."
  default     = true
}

variable "user" {
  type = map(object({
    is_console_access = bool
    is_access_key     = bool
  }))
  description = "(Optional) Provides an IAM User."
  default     = {}
}

variable "group" {
  type        = any
  description = "(Optional) Provides an IAM Group."
  default     = {}
}

variable "pgp_key" {
  type        = string
  description = "(Required) Either a base-64 encoded PGP public key, or a keybase username in the form keybase:username. Used to encrypt the initial console password of IAM user login profiles."
}

variable "name_prefix" {
  type        = string
  description = "(Optional) Prefix of policy name ."
  default     = ""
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
