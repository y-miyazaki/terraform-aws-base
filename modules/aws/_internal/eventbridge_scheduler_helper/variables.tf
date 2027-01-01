#--------------------------------------------------------------
# Variables for eventbridge_scheduler_helper internal module
#--------------------------------------------------------------
variable "is_enabled" {
  description = "(Optional) Master switch to enable/disable the entire module"
  type        = bool
  default     = true
}

variable "create_auto_schedules" {
  description = "(Optional) Whether to create auto-discovered schedules (true) or use manual schedules (false)"
  type        = bool
  default     = false
}

variable "source_schedules" {
  description = "(Optional) Source schedules map to filter (from caller's data processing logic)"
  type        = map(any)
  default     = {}
}

variable "additional_filter_keys" {
  description = "(Optional) Other keys of each schedule object whose values include/exclude patterns are also matched against"
  type        = list(string)
  default     = []
}

variable "auto_schedules_include_list" {
  description = "(Optional) Include filter list (empty = include all)"
  type        = list(string)
  default     = []
}

variable "auto_schedules_exclude_list" {
  description = "(Optional) Exclude filter list"
  type        = list(string)
  default     = []
}

variable "manual_schedules" {
  description = "(Optional) Manual schedules map (when create_auto_schedules = false)"
  type        = map(any)
  default     = {}
}

variable "schedule_expression_start" {
  description = "(Optional) Default start schedule expression to apply when a schedule omits it"
  type        = string
  default     = null
}

variable "schedule_expression_stop" {
  description = "(Optional) Default stop schedule expression to apply when a schedule omits it"
  type        = string
  default     = null
}

variable "primary_key" {
  description = "(Required) The primary key name to use for filtering (e.g., 'instance_id' for EC2, 'db_cluster_identifier' for RDS, 'ecs_service' for ECS)"
  type        = string
}
