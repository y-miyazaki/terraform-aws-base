# Design Document — Terraform Modules and Root Configurations

This document describes the structural conventions, variable design patterns, and naming rules used across the Terraform modules and root configurations in this repository.

## Module Architecture

### Root Module Directory Structure

Each Terraform root module (`terraform/base/`, `terraform/management/audit/`, `terraform/management/root/`, `terraform/monitor/`) follows a consistent layout:

```text
terraform/<layer>/
├── main_provider.tf              # Terraform and provider version constraints
├── main_common_data.tf           # Shared data sources (caller identity)
├── main_central_log.tf           # Log buckets (region = var.region.primary)
├── main_regional_*.tf            # Multi-region services (for_each = var.region.targets)
├── main_central_*.tf             # Single-location services (region = local.region_global or primary)
├── locals.tf                     # Derived values and flag computation
├── variables.tf                  # All input variable declarations
├── terraform.<env>.tfvars        # Environment-specific variable values
├── terraform.<env>.tfbackend     # Environment-specific S3 backend config
└── .tflint.hcl                   # TFLint configuration
```

**File naming rule**: One `main_<service>.tf` file per logical service group. File prefixes: `main_regional_*` (multi-region), `main_central_*` (single location), `main_common_*` (data sources).

### Module Directory Structure

Reusable modules under `modules/aws/` follow a flat structure:

```text
modules/aws/<category>/<module_name>/
├── main.tf         # Resource definitions
├── variables.tf    # Input variables
├── outputs.tf      # Output values
└── scripts/        # External data source scripts (when needed)
```

## Design Policies

### is_enabled Toggle Pattern

Every module and every resource within a root configuration exposes an `is_enabled` boolean. This allows selective activation per environment without removing code.

```hcl
module "aws_security_guardduty" {
  source     = "../../modules/aws/security/guardduty"
  is_enabled = var.security_guardduty.is_enabled && !local.control_tower_managed_services.guardduty
  # ...
}
```

When `is_enabled = false`, the module creates zero resources. This is preferred over `count`/`for_each` at the root level to keep diffs minimal.

### Control Tower Managed Services Override

The `control_tower` variable in `terraform/base/` describes whether Control Tower or Organizations centrally manages each security service. When a service is centrally managed, the corresponding module skips local resource creation to avoid conflicts.

```hcl
locals {
  control_tower_managed_services = {
    guardduty = coalesce(try(var.control_tower.managed_services.guardduty, null), local.is_control_tower_enabled)
    # ... other services
  }
}
```

If `managed_services.<service>` is omitted in the tfvars, it falls back to the top-level `is_enabled` flag.

### Multi-Region Pattern

AWS Provider v6 supports `region` at the resource level. All resources in `terraform/base` explicitly declare their region — no provider aliases are used.

- Regional resources: `main_regional_*.tf` using `for_each = toset(var.region.targets)`
- Central resources: `main_central_*.tf` using `region = local.region_global` or `var.region.primary`
- Common data sources: `main_common_*.tf` (no region — data lookups only)

```hcl
region = {
  primary = "ap-northeast-1"     # Development base, log aggregation
  targets = ["ap-northeast-1", "us-east-1"]
}
```

Global services (IAM, Compute Optimizer, OIDC) are regionless and do not require `region`.

## Variable Design

### Nested Object Variables

Variables representing a single service's configuration are grouped into a typed object. Required boolean `is_enabled` is always the first field:

```hcl
variable "security_guardduty" {
  type = object({
    is_enabled = bool
    aws_guardduty_detector = object({
      # ...
    })
  })
}
```

### Optional Fields with Fallback

Use `optional()` with a default for fields that can be omitted in tfvars. Use `coalesce(try(..., null), default_value)` in `locals.tf` to resolve priority chains:

```hcl
variable "cloudwatch_log_group" {
  type = object({
    retention_in_days = number
    override = optional(object({
      # per-service overrides
    }))
  })
}
```

### Common Variables Across Root Modules

| Variable        | Type                                                 | Description                                                                              |
| --------------- | ---------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `name_prefix`   | `string`                                             | Short prefix applied to all resource names, with a trailing hyphen (e.g., `"myco-dev-"`) |
| `region`        | `object({primary = string, targets = list(string)})` | Primary region and target regions (e.g., `"ap-northeast-1"`)                             |
| `tags`          | `map(any)`                                           | Tags applied to all resources via provider `default_tags`                                |
| `control_tower` | `object`                                             | Control Tower enablement and per-service managed-service flags (`terraform/base` only)   |

## Naming Conventions

### Resource Naming

All resource names use `name_prefix` as a prefix to namespace resources per environment:

```hcl
name = "${var.name_prefix}guardduty-detector"
```

Recommended `name_prefix` format: `<org>-<env>-` (e.g., `acme-dev-`, `acme-prd-`).

### Terraform State Keys

S3 state keys follow the pattern `terraform.<layer>.tfstate`:

| Root Module                   | State Key                   |
| ----------------------------- | --------------------------- |
| `terraform/base/`             | `terraform.base.tfstate`    |
| `terraform/management/audit/` | `terraform.audit.tfstate`   |
| `terraform/management/root/`  | `terraform.root.tfstate`    |
| `terraform/monitor/`          | `terraform.monitor.tfstate` |

The existing monitor environments use `terraform-monitor.tfstate` (see `terraform/monitor/terraform.<env>.tfbackend`). Do not rename the key: Terraform would no longer find the existing state.

### Module Source Paths

Internal modules use relative paths from the root module. Third-party modules use the Terraform Registry with a pinned `version`:

```hcl
# Internal
source = "../../modules/aws/security/guardduty"

# External (always pin version)
source  = "terraform-aws-modules/kms/aws"
version = "4.2.2"
```

## State Management

Each root module uses an S3 backend configured via a per-environment `.tfbackend` file:

```hcl
# terraform/base/terraform.example.tfbackend
bucket  = "base-terraform-state-example"
key     = "terraform.base.tfstate"
region  = "ap-northeast-1"
use_lockfile = true
```

Initialize with an environment-specific backend:

```sh
terraform init -backend-config=terraform.<env>.tfbackend
```

Apply with a matching tfvars file:

```sh
terraform apply -var-file=terraform.<env>.tfvars
```

## Provider Configuration

All root modules declare `required_version = ">= 1.12"` and pin the AWS provider to `>= 6.0.0, < 7.0.0`. Tags are injected globally via `default_tags` on the provider to avoid per-resource tag repetition.

In `terraform/base`, the default provider uses `var.region.primary` as a safety fallback. All resources must explicitly set `region` — the provider region is never relied upon intentionally:

```hcl
provider "aws" {
  region = var.region.primary
  default_tags {
    tags = var.tags
  }
}
```

No provider aliases are defined. The `alias = "global"` and `alias = "us-east-1"` patterns have been removed.

## Cross-References

- [Architecture Overview](./architecture.md) — Account structure and Terraform directory layout
- [Module Catalog](../reference/module-catalog.md) — Index of all reusable modules with purpose and inputs
- [Design Decisions](./design-decisions.md) — Specific decisions: KMS key policy, external data sources, Access Analyzer patterns
