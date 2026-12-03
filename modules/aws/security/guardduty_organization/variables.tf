variable "is_enabled" {
  description = "(Optional) Whether to enable GuardDuty organization configuration"
  type        = bool
  default     = false
}

variable "is_enabled_admin" {
  description = "(Optional) Whether to enable GuardDuty organization admin account designation"
  type        = bool
  default     = false
}

variable "create_detector" {
  description = "(Optional) Whether to create a new GuardDuty detector. Set to true when no detector exists in the target region."
  type        = bool
  default     = false
}

variable "tags" {
  description = "(Optional) Tags to apply to created resources"
  type        = map(any)
  default     = {}
}

variable "admin_account_id" {
  description = "(Required) AWS account ID to designate as the GuardDuty organization admin account"
  type        = string
}

variable "auto_enable_organization_members" {
  description = "(Optional) Whether to auto-enable GuardDuty for new organization members"
  type        = string
  default     = "ALL"
}

variable "members" {
  description = "(Optional) Map of member account ID to email to register explicitly. Use with auto_enable_organization_members = \"NONE\" to restrict members per region."
  type        = map(string)
  default     = {}
}

variable "features" {
  description = "(Optional) GuardDuty organization configuration features"
  type = map(object({
    auto_enable = string
    additional_configurations = optional(list(object({
      name        = string
      auto_enable = string
    })), [])
  }))
  default = {}
}

variable "region" {
  type        = string
  description = "(Optional) AWS region. Defaults to provider region."
  default     = null
}
