variable "tags" {
  description = "(Required) Default tags applied to all resources created by this stack."
  type        = map(string)
}

variable "name_prefix" {
  description = "(Required) Prefix prepended to the names of resources created by this stack."
  type        = string
}

variable "region" {
  description = "(Required) Region configuration for multi-region deployment"
  type = object({
    primary = string
    targets = list(string)
  })
  validation {
    condition     = length(var.region.targets) > 0
    error_message = "region.targets must contain at least one region"
  }
  validation {
    condition     = contains(var.region.targets, var.region.primary)
    error_message = "region.primary must be included in region.targets"
  }
}

variable "cloudwatch_log_group" {
  description = <<-EOT
    (Required) Common CloudWatch Log Group configuration for all services.

    Priority order (higher priority overrides lower):
    1. var.cloudwatch_log_group.override.<service_name>.retention_in_days (highest priority)
    2. var.cloudwatch_log_group.retention_in_days (lowest priority - common default)

    Example:
      cloudwatch_log_group = {
        retention_in_days = 14  # Default for all services
        override = {
          budgets = {
            retention_in_days = 7  # Override for budgets service
          }
          security_cloudtrail = {
            retention_in_days = 90  # Override for security_cloudtrail service
          }
        }
      }
  EOT
  type = object({
    retention_in_days = number
    override = optional(object({
      budgets = optional(object({
        retention_in_days = optional(number)
      }))
      common_lambda_vpc_flow_log = optional(object({
        retention_in_days = optional(number)
      }))
      jit_access = optional(object({
        retention_in_days = optional(number)
      }))
      security_cloudtrail = optional(object({
        retention_in_days = optional(number)
      }))
    }))
  })
}

variable "slack" {
  description = <<-EOT
    (Required) Common Slack configuration for all Lambda functions.

    Priority order (higher priority overrides lower):
    1. var.slack.override.<function_name> (highest priority)
    2. var.<function_name>.aws_lambda_function.environment.SLACK_* (middle priority)
    3. var.slack (lowest priority - common defaults)

    The common bot token (oauth_access_token) is not a variable; it is read from sops/root.enc.yaml.

    Example:
      slack = {
        channel_id         = "C-common-channel"
        override = {
          budgets = {
            channel_id = "C-budgets-specific-channel"
          }
        }
      }
  EOT
  type = object({
    channel_id = string
    override = optional(object({
      budgets = optional(object({
        channel_id = optional(string)
      }))
      security_cloudtrail = optional(object({
        channel_id = optional(string)
      }))
    }))
  })
  #   sensitive = true
}

variable "kms" {
  description = "(Required) KMS key settings (deletion window and key rotation) used to encrypt data of supported services."
  type = map(object({
    description             = string
    deletion_window_in_days = number
    is_enabled              = bool
  }))
}

variable "oidc_github" {
  description = "(Required) GitHub Actions IAM OIDC identity provider and role settings. dangerously_attach_admin_policy should be false in production."
  type = object({
    is_enabled                      = bool
    dangerously_attach_admin_policy = bool
    iam_role_policy_names           = list(string)
    create_oidc_provider            = bool
    github_subjects                 = list(string)
    iam_role_name                   = string
    iam_role_path                   = string
  })
}

variable "budgets" {
  description = "(Required) AWS Budgets settings, including budget limits and cost alert notification."
  type = object({
    is_enabled = bool
    aws_budgets_budget = object({
      name         = string
      limit_amount = string
      time_unit    = optional(string, "MONTHLY")
      cost_filter  = optional(list(any), [])
      notification = list(object({
        comparison_operator        = string
        threshold                  = string
        threshold_type             = string
        notification_type          = string
        subscriber_email_addresses = list(string)
        subscriber_sns_topic_arns  = optional(list(string))
      }))
    })
    aws_eventbridge_schedule = object({
      name                = string
      schedule_expression = string
      description         = string
    })
    aws_lambda_function = object({
      environment = map(string)
    })
  })
}

variable "common_lambda" {
  description = "(Required) Common Lambda settings (for example VPC placement) shared by the Lambda functions in this stack."
  type = object({
    vpc = object({
      is_enabled = bool
      create_vpc = bool
      exists = optional(object({
        private_subnets   = list(string)
        security_group_id = string
      }))
      new = optional(object({
        name                                      = string
        cidr                                      = string
        private_subnets                           = list(string)
        public_subnets                            = list(string)
        enable_dns_support                        = bool
        enable_dns_hostnames                      = bool
        enable_nat_gateway                        = bool
        single_nat_gateway                        = bool
        one_nat_gateway_per_az                    = bool
        enable_vpn_gateway                        = bool
        enable_flow_log                           = bool
        create_flow_log_cloudwatch_log_group      = bool
        create_flow_log_cloudwatch_iam_role       = bool
        flow_log_max_aggregation_interval         = number
        flow_log_cloudwatch_log_group_name_prefix = string
        flow_log_file_format                      = string
      }))
    })
    aws_iam_role = optional(object({
      description = optional(string)
      name        = string
      path        = string
    }))
    aws_iam_policy = optional(object({
      description = optional(string)
      name        = string
      path        = string
    }))
  })
}

variable "security_cloudtrail" {
  description = "(Required) CloudTrail settings, including CloudWatch log metric filters, alarms and notification."
  type = object({
    is_enabled = bool
    aws_cloudwatch_log = optional(map(object({
      aws_cloudwatch_log_metric_filter = object({
        name    = string
        pattern = string
        metric_transformation = list(object({
          name      = string
          namespace = string
          value     = string
        }))
      })
      aws_cloudwatch_metric_alarm = object({
        alarm_name          = string
        comparison_operator = string
        evaluation_periods  = number
        period              = number
        statistic           = string
        threshold           = number
        threshold_metric_id = optional(string)
        actions_enabled     = bool
        alarm_description   = string
        datapoints_to_alarm = number
        dimensions          = optional(map(string))
        treat_missing_data  = string
      })
    })), {})
    aws_sns_topic = optional(object({
      name                                     = string
      name_prefix                              = optional(string)
      display_name                             = optional(string)
      delivery_policy                          = optional(string)
      application_success_feedback_role_arn    = optional(string)
      application_success_feedback_sample_rate = optional(number)
      application_failure_feedback_role_arn    = optional(string)
      http_success_feedback_role_arn           = optional(string)
      http_success_feedback_sample_rate        = optional(number)
      http_failure_feedback_role_arn           = optional(string)
      lambda_success_feedback_role_arn         = optional(string)
      lambda_success_feedback_sample_rate      = optional(number)
      lambda_failure_feedback_role_arn         = optional(string)
      sqs_success_feedback_role_arn            = optional(string)
      sqs_success_feedback_sample_rate         = optional(number)
      sqs_failure_feedback_role_arn            = optional(string)
    }))
    aws_sns_topic_subscription = optional(object({
      protocol                        = string
      endpoint_auto_confirms          = optional(bool, false)
      confirmation_timeout_in_minutes = optional(number)
      raw_message_delivery            = optional(bool)
      filter_policy                   = optional(string)
      delivery_policy                 = optional(string)
      redrive_policy                  = optional(string)
    }))
    cloudwatch_2_event_exclusions = optional(list(object({
      event_source      = optional(string)
      event_name        = optional(string)
      user_identity_arn = optional(string)
    })), [])
    cloudwatch_4_event_exclusions = optional(list(object({
      event_source      = optional(string)
      event_name        = optional(string)
      role_name         = optional(string)
      user_identity_arn = optional(string)
    })), [])
  })
}

variable "jit_access" {
  description = <<-EOT
    (Required) JIT (Just-In-Time) privileged access configuration.
    Manages temporary IAM Identity Center Permission Set assignments via Slack.
  EOT
  type = object({
    is_enabled = bool
    slack = object({
      # Slack channel ID for approval notifications.
      approver_channel_id = string
      # The Slack bot token, the signing secret and the Workflow Builder shared secret are not variables; they are read from sops/root.enc.yaml (jit_access.bot_token, jit_access.signing_secret, jit_access.workflow_secret).
      # Slack User ID → Identity Center User ID mapping for users whose Slack email doesn't match Identity Center UserName.
      user_mappings = optional(map(string), {})
      # Whether to create the /workflow/request endpoint for Slack Workflow Builder webhooks. Requires jit_access.workflow_secret in sops/root.enc.yaml and a Lambda build that reads it from the secret.
      workflow_enabled = optional(bool, false)
    })
    # Map of JIT access profiles.
    profiles = map(object({
      account_id           = string
      approvers            = list(string)
      description          = optional(string, "")
      max_duration_minutes = number
      permission_set_name  = string
    }))
    # EventBridge schedule expression for cleanup checker.
    cleanup_schedule_expression = optional(string, "rate(15 minutes)")
    # Timezone for Lambda (TZ environment variable).
    timezone = optional(string, "UTC")
  })
}

variable "identity_center" {
  description = <<-EOT
    (Required) IAM Identity Center configuration managed by the aws-ia/iam-identity-center module.
    Only the listed groups, users, permission sets and account assignments are managed; existing ones are referenced with the existing_* maps and are not imported.
    The Identity Center instance must exist in region.primary (the Identity Center home Region).
  EOT
  type = object({
    is_enabled = bool
    # Account assignments (group or user -> permission sets -> AWS accounts).
    account_assignments = optional(map(object({
      account_ids     = list(string)
      permission_sets = list(string)
      principal_idp   = optional(string, "INTERNAL")
      principal_name  = string
      principal_type  = string
    })), {})
    # Existing permission sets referenced by name (not managed).
    existing_permission_sets = optional(map(object({
      permission_set_name = string
    })), {})
    # Existing groups referenced by name (not managed).
    existing_sso_groups = optional(map(object({
      group_name = string
    })), {})
    # Permission sets backed by AWS managed policies.
    permission_sets = optional(map(object({
      aws_managed_policies = optional(list(string), [])
      description          = optional(string)
      session_duration     = optional(string, "PT1H")
      tags                 = optional(map(string), {})
    })), {})
    # Groups created in the Identity Store.
    sso_groups = optional(map(object({
      group_description = optional(string)
      group_name        = string
    })), {})
    # Users created in the Identity Store (personal data; keep out of the example file).
    sso_users = optional(map(object({
      email            = string
      family_name      = string
      given_name       = string
      group_membership = list(string)
      user_name        = string
    })), {})
  })

  validation {
    condition = alltrue([
      for a in values(var.identity_center.account_assignments) : contains(["GROUP", "USER"], a.principal_type) && contains(["INTERNAL", "EXTERNAL"], a.principal_idp) && !(a.principal_type == "USER" && a.principal_idp == "EXTERNAL")
    ])
    error_message = "account_assignments.principal_type must be GROUP or USER, and principal_idp must be INTERNAL or EXTERNAL. USER with EXTERNAL is not supported because existing users are not passed to the module."
  }
  validation {
    condition = alltrue(flatten([
      for a in values(var.identity_center.account_assignments) : [for id in a.account_ids : can(regex("^[0-9]{12}$", id))]
    ]))
    error_message = "account_assignments.account_ids must be 12-digit AWS account IDs."
  }
}
