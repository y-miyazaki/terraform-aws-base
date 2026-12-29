# Initial Setup (Common)

Common prerequisites before running any Terraform stack (`base`, `management/audit`, `management/root`, `monitor`).

## Prerequisites

| Step | Action                                                                       | Notes                                                                                                                                                                    |
| ---- | ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 1    | Remove root account access key                                               | Security requirement — do this via AWS Console                                                                                                                           |
| 2    | Create IAM user/group for Terraform                                          | Create group (e.g., `deploy`) with `AdministratorAccess`, add user (e.g., `terraform`) with programmatic access only                                                     |
| 3    | Create S3 bucket for Terraform state                                         | See [script usage](#create-state-bucket) below                                                                                                                           |
| 4    | Copy and rename `terraform.example.tfvars` and `terraform.example.tfbackend` | To `terraform.{env}.tfvars` and `terraform.{env}.tfbackend`. Search for `CUSTOMIZE` comments to identify required changes; set the state bucket name in the backend file |
| 5    | Run `terraform init` and `terraform apply`                                   | See [Run Terraform](#run-terraform) below. May need a second `apply` if conflicts occur                                                                                  |

## Create State Bucket

Set `AWS_PROFILE` (or other AWS credentials) in your environment, then use the provided script to create an S3 bucket with optional random suffix:

```bash
./scripts/terraform/aws/init_state.sh -r {region} -b {bucket-name} [-s]
```

| Flag | Description                              |
| ---- | ---------------------------------------- |
| `-r` | AWS region (e.g., `ap-northeast-1`)      |
| `-b` | S3 bucket name                           |
| `-s` | Append random hash suffix to bucket name |

**Example:**

```bash
./scripts/terraform/aws/init_state.sh -r ap-northeast-1 -b base-terraform-state- -s
# Output: Bucket name:    base-terraform-state-xxxxxxxxxx
```

## Prepare Secrets

Secrets are kept encrypted with SOPS, not in tfvars. Before the first `plan`, create the KMS key and the encrypted file of the stack: see [Manage Secrets with SOPS](./manage-secrets-with-sops.md).

## Run Terraform

```bash
terraform -chdir=terraform/{stack} init -backend-config=terraform.{env}.tfbackend
terraform -chdir=terraform/{stack} apply -var-file=terraform.{env}.tfvars
```

> **Note:** The first `apply` may fail due to eventual consistency or dependency ordering. Run it again if this occurs.

## Next Steps

- [Manage Secrets with SOPS](./manage-secrets-with-sops.md)
- [Base Terraform Configuration Guide](./configure-base-tfvars.md)
- [Monitor Terraform Configuration Guide](./configure-monitor-tfvars.md)
- [Management Audit Terraform Configuration Guide](./configure-management-audit-tfvars.md)
- [Management Root Terraform Configuration Guide](./configure-management-root-tfvars.md)
