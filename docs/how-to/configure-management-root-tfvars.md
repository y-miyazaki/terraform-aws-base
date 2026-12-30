# Management Root Terraform Configuration Guide

## Overview

Configuration for the **Management (Root) account** — the top-level account that owns the AWS Organization.

**Stack:** `terraform/management/root/`
**Example file:** [terraform.example.tfvars](https://github.com/y-miyazaki/terraform-aws-base/blob/main/terraform/management/root/terraform.example.tfvars)
**Initial setup:** See [Initial Setup (Common)](./initial-setup.md)

**Customization markers:** In `terraform.example.tfvars` (and env copies), search for `CUSTOMIZE` comments — they mark values that require environment-specific changes.

**What it configures:**

| Service     | Purpose                                  |
| ----------- | ---------------------------------------- |
| Budgets     | Cost monitoring and alerting             |
| CloudTrail  | Organization-level audit trail           |
| OIDC GitHub | CI/CD integration                        |
| JIT Access  | Just-In-Time privileged access via Slack |
| Lambda      | Automation utilities                     |

**Relationship to other stacks:**

- Audit account (`management/audit`) handles delegated security administration
- Member accounts (`base`) are governed by organizational policies defined here
- Control Tower manages CloudTrail directly; `security_cloudtrail` is for non-CT environments

## Required Settings

| Variable (tfvars path)                                                 | Description                                       | Example                           |
| ---------------------------------------------------------------------- | ------------------------------------------------- | --------------------------------- |
| `region.primary`                                                       | Primary AWS region                                | `"ap-northeast-1"`                |
| `region.targets`                                                       | All regions where regional resources are deployed | `["ap-northeast-1", "us-east-1"]` |
| `budgets.aws_budgets_budget.notification[].subscriber_email_addresses` | Email(s) for budget notifications                 | `["admin@example.com"]`           |

## Optional Settings

### Tags and Naming

| Variable (tfvars path) | Description          | Default     |
| ---------------------- | -------------------- | ----------- |
| `tags.env`             | Environment name     | `"example"` |
| `tags.service`         | Service/project name | `"base"`    |
| `name_prefix`          | Resource name prefix | `"base-"`   |

### CloudWatch Log Groups

Same centralized pattern as other stacks. See [Base Terraform Configuration Guide](./configure-base-tfvars.md#cloudwatch-log-groups) for detailed explanation.

<details markdown>
<summary>Available override services</summary>

| Service Name                 | Description                | Recommended |
| ---------------------------- | -------------------------- | ----------- |
| `budgets`                    | Budget alerts Lambda logs  | 7 days      |
| `jit_access`                 | JIT access Lambda logs     | 14 days     |
| `security_cloudtrail`        | CloudTrail security events | 90 days     |
| `common_lambda_vpc_flow_log` | VPC Flow Logs processing   | 7 days      |

</details>

### Slack Notifications

> **Secrets:** `slack.oauth_access_token`, `jit_access.bot_token` and `jit_access.signing_secret` are not set in tfvars. Keep them in `terraform/management/root/sops/root.enc.yaml` (SOPS); Terraform decrypts the file at plan time. Before the first plan, create the encrypted file: see [Manage Secrets with SOPS](./manage-secrets-with-sops.md).

```hcl
slack = {
  # oauth_access_token is not set here; it is kept in terraform/management/root/sops/root.enc.yaml
  channel_id         = "C0XXXXXXXXX"
  override = {
    budgets             = { channel_id = "C-FINANCE" }
    security_cloudtrail = { channel_id = "C-SECURITY" }
  }
}
```

### KMS

```hcl
kms = {
  root = {
    description             = "This key used for root default."
    deletion_window_in_days = 7
    is_enabled              = true
  }
}
```

### OIDC GitHub

```hcl
oidc_github = {
  is_enabled                      = true
  dangerously_attach_admin_policy = false  # Use false in production!
  iam_role_policy_names           = ["ReadOnlyAccess"]
  create_oidc_provider            = true
  github_subjects                 = ["your-org/infrastructure-repo"]
  iam_role_name                   = "oidc-github-root-role"
  iam_role_path                   = "/"
}
```

### Budgets

```hcl
budgets = {
  is_enabled = true
  aws_budgets_budget = {
    name         = "budgets-monthly"
    limit_amount = "1000.0"     # Adjust per environment
    time_unit    = "MONTHLY"
    notification = [{
      comparison_operator        = "GREATER_THAN"
      threshold                  = "80"
      threshold_type             = "PERCENTAGE"
      notification_type          = "ACTUAL"
      subscriber_email_addresses = ["admin@example.com"]
      subscriber_sns_topic_arns  = null
    }]
  }
}
```

| Environment | Recommended `limit_amount` |
| ----------- | -------------------------- |
| Development | $50–200                    |
| Staging     | $200–500                   |
| Production  | $500+                      |

### Organizations Policy (SCP)

This repository does not manage SCPs or Organizations policies. Configure guardrails through AWS Control Tower controls.

### CloudTrail

Monitors and alerts on specific CloudTrail events (e.g., EC2 termination, IAM changes).

The Control Tower module also creates the following alarms without any tfvars entry. Both alarms send ALARM notifications through the same SNS topic as the other CloudTrail alarms. They send no recovery (OK) notification.

| Alarm                                 | Condition (5-minute window)                                                                                                         |
| ------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| `console-login-failure-burst`         | 5 or more failed `ConsoleLogin` events (IAM user or root sign-in failures)                                                          |
| `unauthorized-operation-api-burst`    | 100 or more `UnauthorizedOperation` / `AccessDenied` errors, after applying `cloudwatch_2_event_exclusions`                         |
| `identity-center-login-failure-burst` | 10 or more failed IAM Identity Center sign-in credential verifications (`CredentialVerification` with a `Failure` result)           |
| `security-service-disable`            | One call that disables, deletes or detaches GuardDuty, Security Hub, Macie, Inspector or Access Analyzer (denied attempts included) |

The thresholds are module inputs (`console_login_failure_threshold`, `unauthorized_operation_burst_threshold`, `identity_center_login_failure_threshold`) with these defaults. `security-service-disable` has no threshold; it matches the disable, delete and detach calls by name, so benign calls such as `DisableImportFindingsForProduct` do not raise it. CloudWatch.2 still alerts on a single event; the burst alarm alerts on volume.

```hcl
security_cloudtrail = {
  is_enabled = false
  aws_cloudwatch_log = {
    cloudtrail_logs_terminate = {
      aws_cloudwatch_log_metric_filter = {
        name    = "cloudtrail-logs-terminate"
        pattern = "{ $.eventName = \"Terminate*\" }"
        ...
      }
    }
  }
}
```

### Lambda VPC Configuration

Same pattern as other stacks. See [Base Terraform Configuration Guide](./configure-base-tfvars.md#lambda-vpc-configuration).

### JIT Access

Just-In-Time privileged access via Slack with automatic revocation.

**Prerequisites:**

1. Slack App with required scopes (`chat:write`, `commands`, `users:read`, `users:read.email`)
2. Lambda zip at `lambda/outputs/go_jit_access.zip`
3. IAM Identity Center enabled

**Full specification:** [JIT Access System Specification](../reference/jit-access-specification.md)

```hcl
jit_access = {
  is_enabled                  = true
  cleanup_schedule_expression = "rate(15 minutes)"
  profiles = {
    Production-AWSAdministratorAccess = {
      account_id           = "123456789012"
      permission_set_name  = "PermissionSetName"
      max_duration_minutes = 60
      approvers            = ["UXXXXXXXXXX"]
      description          = "production administrator access"
    }
  }
  slack = {
    approver_channel_id = "CXXXXXXXXXX"
    # bot_token is not set here; it is kept in terraform/management/root/sops/root.enc.yaml
    # signing_secret is not set here; it is kept in terraform/management/root/sops/root.enc.yaml
    user_mappings       = {}
    workflow_enabled    = false # true creates /workflow/request; the secret is jit_access.workflow_secret in the SOPS file
  }
}
```

<details markdown>
<summary>How to get required values</summary>

| Value                                     | How to Get                                                                                                      |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `account_id`                              | AWS Console → Organizations → Accounts                                                                          |
| `permission_set_name`                     | IAM Identity Center → Permission sets → Name (ARN is resolved automatically)                                    |
| `approvers` (Slack User IDs)              | Slack profile → "..." → "Copy member ID"                                                                        |
| `approver_channel_id`                     | Channel details → "Channel ID" at bottom                                                                        |
| `bot_token`                               | api.slack.com → Your App → OAuth & Permissions                                                                  |
| `signing_secret`                          | api.slack.com → Your App → Basic Information → App Credentials                                                  |
| Identity Center User ID                   | `aws identitystore list-users --identity-store-id <id> --filters AttributePath=UserName,AttributeValue=<email>` |
| `workflow_secret` (SOPS file, not tfvars) | `openssl rand -base64 32`; set it as `jit_access.workflow_secret` in `sops/root.enc.yaml`                       |

</details>

**Lambda-side change required for `workflow_enabled = true`:** the JIT access Lambda code (another repository) must read `workflow_secret` at run time from the Slack secret JSON (`SLACK_SECRET_ARN`); the former `WORKFLOW_SECRET` environment variable no longer exists. Keep `workflow_enabled = false` until the deployed Lambda build does this.

### IAM Identity Center

Manages Identity Center groups, users, permission sets and account assignments with the [aws-ia/iam-identity-center](https://registry.terraform.io/modules/aws-ia/iam-identity-center/aws/1.0.4) module, pinned to version 1.0.4. The setting is `identity_center` in `terraform.<env>.tfvars`; it is disabled by default (`is_enabled = false`).

**Prerequisites:**

1. IAM Identity Center is enabled, and its instance is in `region.primary` (the Identity Center home Region).
2. The `hashicorp/awscc` provider is required by the module. Run `terraform init -upgrade` once after pulling this change.

**Behavior:**

- Existing Identity Center objects are not imported. Terraform manages only the groups, users, permission sets and assignments listed in `identity_center`.
- Reference existing groups and permission sets with `existing_sso_groups` and `existing_permission_sets` so that new assignments can use them without managing them.
- In `account_assignments`, `principal_idp = "INTERNAL"` refers to a group or user created in `sso_groups` / `sso_users`, and `principal_name` is its map key. `principal_idp = "EXTERNAL"` refers to an existing group in `existing_sso_groups`, and its map key must equal `principal_name`. `USER` with `EXTERNAL` is rejected by validation.
- Permission sets use AWS managed policies only. Customer managed policies, inline policies and permissions boundaries are not exposed because tfvars cannot call `jsonencode()`.
- New permission sets create `AWSReservedSSO_*` roles in the assigned accounts. The CloudWatch.4 exclusions in `security_cloudtrail.cloudwatch_4_event_exclusions` already cover role-policy changes made by `AWSServiceRoleForSSO`.

**Trial procedure:**

1. Add one new group, one new permission set and one assignment to a non-production account.
2. Set `is_enabled = true` and run `terraform plan`. Confirm that only the new objects are created and no existing assignment changes.
3. Apply, then confirm sign-in through the access portal.

## Validation Checklist

| Category   | Check                                               |
| ---------- | --------------------------------------------------- |
| Slack      | OAuth token valid, default channel set              |
| Budget     | `limit_amount` appropriate for account spend        |
| Budget     | At least one subscriber email configured            |
| CloudTrail | Metric filters configured for critical events       |
| GitHub     | OIDC repositories listed, admin policy disabled     |
| KMS        | Key rotation enabled, deletion window set           |
| JIT Access | `bot_token` and `signing_secret` in SOPS            |
| JIT Access | `approver_channel_id` correct                       |
| JIT Access | At least one profile with valid permission set name |
| JIT Access | Lambda zip exists at expected path                  |

## Related Documents

- [Initial Setup (Common)](./initial-setup.md) — S3 state bucket, IAM user creation
- [Management Audit Terraform Configuration Guide](./configure-management-audit-tfvars.md) — Audit account
- [Base Terraform Configuration Guide](./configure-base-tfvars.md) — Member accounts
- [JIT Access System Specification](../reference/jit-access-specification.md) — Full system specification
- [Troubleshooting](./troubleshooting.md) — Common issues and resolution
