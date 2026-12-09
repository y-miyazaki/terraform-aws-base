# Manage Secrets with SOPS

## Overview

Secret values (Slack tokens, signing secrets, and similar) are not written in `terraform.<env>.tfvars`. Each stack keeps them encrypted with [SOPS](https://github.com/getsops/sops) in a file under `terraform/<stack>/sops/`. Terraform decrypts the file at plan time with the `carlpett/sops` provider (an ephemeral resource in `main_regional_secretsmanager.tf` or `main_central_secretsmanager.tf`), and the encryption key is an AWS KMS key.

The encrypted files are committed to Git. Plaintext secret files are not: `.gitignore` excludes every `.yaml` and `.yml` under `sops/` except `*.enc.yaml`, `.sops.yaml` and `example.yaml`.

## What Is Stored Where

| Stack              | Encrypted file                                   | Keys                                                                                                                                                                                    | Read by Terraform |
| ------------------ | ------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| `base`             | `terraform/base/sops/<env>.enc.yaml`             | `slack.oauth_access_token`, `slack.version_unencrypted`                                                                                                                                 | Yes               |
| `monitor`          | `terraform/monitor/sops/<env>.enc.yaml`          | `slack.oauth_access_token`, `devops_agent.webhook_url`, `devops_agent.webhook_hmac_secret`, `slack.version_unencrypted`, `devops_agent.version_unencrypted`                             | Yes               |
| `management/root`  | `terraform/management/root/sops/root.enc.yaml`   | `slack.oauth_access_token`, `jit_access.bot_token`, `jit_access.signing_secret`, `jit_access.workflow_secret` (optional), `slack.version_unencrypted`, `jit_access.version_unencrypted` | Yes               |
| `management/audit` | `terraform/management/audit/sops/audit.enc.yaml` | none (empty scaffold)                                                                                                                                                                   | No                |

`<env>` is `tags.env` in `terraform.<env>.tfvars` (one file per environment). Each `sops/` directory also holds:

- `.sops.yaml` — SOPS creation rules: which KMS key encrypts which file.
- `example.yaml` — plaintext template with dummy values and a comment for every key. It is the only plaintext file kept in Git.
- `README.md` — the commands for that stack.

No secret value is set in tfvars. The Workflow Builder shared secret of JIT access is `jit_access.workflow_secret` in `root.enc.yaml` (optional); `jit_access.slack.workflow_enabled` in tfvars is only a boolean switch.

## Prerequisites

- `sops` is installed (`mise.toml` pins it).
- The AWS CLI is installed and your profile can use KMS in the target account.
- You can run `scripts/terraform/aws/init_sops_kms.sh`.

## Set Up a New Environment

1. Create the KMS key once per account. The script is idempotent and prints the key ARN:

   ```bash
   export AWS_PROFILE=<profile of the target account>
   scripts/terraform/aws/init_sops_kms.sh --alias base-sops-key --dry-run   # review the key policy
   scripts/terraform/aws/init_sops_kms.sh --alias base-sops-key
   ```

2. Add a rule for the new file to `terraform/<stack>/sops/.sops.yaml`. `path_regex` matches the file name and `kms` is the ARN from step 1:

   ```yaml
   creation_rules:
     - path_regex: <env>\.enc\.yaml$
       kms: arn:aws:kms:<region>:<account-id>:key/<key-id>
   ```

3. Copy the template and replace the dummy values:

   ```bash
   cp terraform/<stack>/sops/example.yaml tmp/sops-plain.yaml
   ```

4. Encrypt the copy from the repository root, then delete the plaintext:

   ```bash
   SOPS_CONFIG=terraform/<stack>/sops/.sops.yaml sops encrypt \
     --filename-override terraform/<stack>/sops/<env>.enc.yaml \
     --output terraform/<stack>/sops/<env>.enc.yaml tmp/sops-plain.yaml
   rm tmp/sops-plain.yaml
   ```

5. Set `tags.env` in `terraform.<env>.tfvars` to the same `<env>` (`base` and `monitor`). The stack reads `sops/<env>.enc.yaml`; `management/root` always reads `sops/root.enc.yaml`.

The full per-stack commands are in each `sops/README.md`.

## Edit a Secret

```bash
export AWS_PROFILE=<profile of the account>
sops edit terraform/<stack>/sops/<env>.enc.yaml
```

`sops edit` keeps the file encrypted on disk. Do not decrypt to a file. Write every value as a quoted string, because YAML turns an unquoted number-like value into a number.

## Grant Access

Who may encrypt and decrypt is granted by IAM policies on the KMS key: `kms:Encrypt`, `kms:Decrypt` and `kms:DescribeKey`. Grant them to the people who run `sops edit` and to the CI role that runs `terraform plan` and `terraform apply`. Without `kms:Decrypt`, the plan fails at the SOPS data source.

## Important Behavior

- **State:** The `base`, `monitor` and `management/root` stacks read their file with an ephemeral resource and write the values to Secrets Manager (`<prefix>/slack/base`, `<prefix>/slack/monitor` and `<prefix>/devops-agent/alert-webhook`, `<prefix>/slack/root` and `<prefix>/jit-access/slack`, which also holds the optional `workflow_secret`) with a write-only argument, so the values never enter the state; their Lambda functions read the secrets at run time (`SLACK_SECRET_ARN`, `DEVOPS_AGENT_WEBHOOK_SECRET_ARN`). A value set in tfvars (`jit_access.slack.workflow_secret`) still enters the state and the Lambda environment. Keep the state backend encrypted and access-controlled.
- **Plan output:** On the first plan after the migration, each Lambda function shows `SLACK_OAUTH_ACCESS_TOKEN` removed and `SLACK_SECRET_ARN` added (the JIT access function shows `SLACK_BOT_TOKEN` and `SLACK_SIGNING_SECRET` removed and `SLACK_SECRET_ARN` added; if `jit_access.slack.workflow_secret` was set before, `WORKFLOW_SECRET` is removed too).
- **Write-only values:** Terraform cannot detect a change of a write-only value. After `sops edit` on the file, increment the matching `*.version_unencrypted` key (`slack`, `devops_agent` for `monitor`, `jit_access` for `management/root`) in the same file and apply. The webhook credentials are the same in every account; when the webhook is re-created, update every environment file. See [Monitor Features Detail](../reference/features-monitor.md).
- **Workflow secret (Lambda-side change required):** `jit_access.workflow_secret` is written to the JSON key `workflow_secret` of `<prefix>/jit-access/slack`; the Lambda function no longer gets `WORKFLOW_SECRET` as an environment variable. The Lambda code (another repository) must read the key from the secret in `SLACK_SECRET_ARN` at run time before you set `jit_access.slack.workflow_enabled = true`. Omit the key when the endpoint is disabled, and increment `jit_access.version_unencrypted` when you add, change or remove it.
- **CI:** The CI workflows for `base`, `monitor` and `management/root` also run when `sops/**` changes. `management/audit` is not included because Terraform does not read its file yet.
- **Example tfvars:** `terraform.example.tfvars` sets `tags.env = "example"`, so a plan with it needs an `example.enc.yaml` that you create from `example.yaml` with your own key.

## Rotate a Secret

1. Issue the new value at the source (for example, rotate the Slack bot token).
2. Run `sops edit` on every affected environment file and replace the value.
3. Run `terraform plan` and `terraform apply` for each stack.

The old values remain in the Git history of the commits before this migration. Rotate any token that was ever committed in plaintext.

## Related

- [Base Terraform Configuration Guide](./configure-base-tfvars.md)
- [Monitor Terraform Configuration Guide](./configure-monitor-tfvars.md)
- [Management Audit Terraform Configuration Guide](./configure-management-audit-tfvars.md)
- [Management Root Terraform Configuration Guide](./configure-management-root-tfvars.md)
- [Design Decisions](../explanation/design-decisions.md)
