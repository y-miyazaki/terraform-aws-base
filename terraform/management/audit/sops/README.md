# terraform/management/audit/sops

Secrets of the `terraform/management/audit` stack, one SOPS file (`audit.enc.yaml`). It holds the secrets of the stack (none yet).

## Status

The stack has no secrets yet (the Slack channel and team IDs in `terraform.audit.tfvars` are not secret), so `audit.enc.yaml` is an empty scaffold (`secrets: {}`) and Terraform does not read it. To use it:

1. Add the secrets as top-level keys with `sops edit terraform/management/audit/sops/audit.enc.yaml`.
2. Add the `carlpett/sops` provider to `main_provider.tf`, and a `data "sops_file"` and `local.sops_secrets` to `main_common_data.tf`, as in `terraform/management/root`.
3. Add `terraform/management/audit/sops/**` to the `paths` of `.github/workflows/on-ci-push-management-audit.yaml`.

## Contents of a file

```yaml
secrets: {}
```

Write every value as a quoted string. `example.yaml` explains each key. Terraform does not read the file yet (see Status).

## Files

| File             | Role                                                                             |
| ---------------- | -------------------------------------------------------------------------------- |
| `.sops.yaml`     | SOPS creation rules: which KMS key encrypts which file (matched by `path_regex`) |
| `audit.enc.yaml` | Encrypted secrets, committed to Git                                              |
| `example.yaml`   | Plaintext template with dummy values, the only plaintext file kept in Git        |

## Set up a new file from `example.yaml`

Prerequisites: `sops` and the AWS CLI are installed, and your AWS profile can use KMS in the target account.

1. Create the KMS key (once per account). The script is idempotent and prints the key ARN on stdout:

   ```sh
   export AWS_PROFILE=<profile of the target account>
   scripts/terraform/aws/init_sops_kms.sh --alias base-sops-key --dry-run   # review the key policy
   scripts/terraform/aws/init_sops_kms.sh --alias base-sops-key
   ```

2. Add a rule for the new file to `.sops.yaml`. `path_regex` matches the file name and `kms` is the ARN from step 1:

   ```yaml
   creation_rules:
     - path_regex: audit\.enc\.yaml$
       kms: arn:aws:kms:<region>:<account-id>:key/<key-id>
   ```

   SOPS applies the first rule that matches. Keep one rule per file.

3. Copy the template to `tmp/` and replace the dummy values:

   ```sh
   cp terraform/management/audit/sops/example.yaml tmp/sops-plain.yaml
   ```

4. Encrypt the copy and delete the plaintext. Run it from the repository root; `SOPS_CONFIG` points SOPS to the `.sops.yaml` of this directory and `--filename-override` selects the rule:

   ```sh
   SOPS_CONFIG=terraform/management/audit/sops/.sops.yaml sops encrypt \
     --filename-override terraform/management/audit/sops/audit.enc.yaml \
     --output terraform/management/audit/sops/audit.enc.yaml tmp/sops-plain.yaml
   rm tmp/sops-plain.yaml
   ```

5. Check that it decrypts (the output shows the secrets, so do not paste it anywhere): `sops decrypt terraform/management/audit/sops/audit.enc.yaml`

## Edit

```sh
export AWS_PROFILE=<profile of the account>
sops edit terraform/management/audit/sops/audit.enc.yaml
```

`sops edit` keeps the file encrypted on disk. Do not decrypt to a file.

## Access

Who may encrypt and decrypt is granted by IAM policies on the key (`kms:Encrypt`, `kms:Decrypt`, `kms:DescribeKey`), for people and for the CI role that runs `terraform plan/apply`.

## State

The values are stored in the Terraform state (marked sensitive, not hidden). Keep the state backend encrypted and access-controlled.
