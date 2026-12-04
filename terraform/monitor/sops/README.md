# terraform/monitor/sops

Secrets of the `terraform/monitor` stack, one SOPS file per environment (`<env>.enc.yaml`). They replace the secret values that used to sit in `terraform.<env>.tfvars`.

## Contents of a file

```yaml
slack:
  oauth_access_token: "xoxb-..." # common Slack bot token of the alert Lambda functions
devops_agent: # optional, see example.yaml
  webhook_hmac_secret: "..." # HMAC secret of the DevOps Agent generic webhook
```

Write every value as a quoted string. `example.yaml` explains each key. The stack reads the file with `data "sops_file"` in `main_common_data.tf` (`local.sops_secrets`).

## Files

| File             | Role                                                                             |
| ---------------- | -------------------------------------------------------------------------------- |
| `.sops.yaml`     | SOPS creation rules: which KMS key encrypts which file (matched by `path_regex`) |
| `<env>.enc.yaml` | Encrypted secrets, committed to Git                                              |
| `example.yaml`   | Plaintext template with dummy values, the only plaintext file kept in Git        |

## Set up a new environment from `example.yaml`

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
     - path_regex: <env>\.enc\.yaml$
       kms: arn:aws:kms:<region>:<account-id>:key/<key-id>
   ```

   SOPS applies the first rule that matches. Keep one rule per file.

3. Copy the template to `tmp/` and replace the dummy values:

   ```sh
   cp terraform/monitor/sops/example.yaml tmp/sops-plain.yaml
   ```

4. Encrypt the copy and delete the plaintext. Run it from the repository root; `SOPS_CONFIG` points SOPS to the `.sops.yaml` of this directory and `--filename-override` selects the rule:

   ```sh
   SOPS_CONFIG=terraform/monitor/sops/.sops.yaml sops encrypt \
     --filename-override terraform/monitor/sops/<env>.enc.yaml \
     --output terraform/monitor/sops/<env>.enc.yaml tmp/sops-plain.yaml
   rm tmp/sops-plain.yaml
   ```

5. Check that it decrypts (the output shows the secrets, so do not paste it anywhere): `sops decrypt terraform/monitor/sops/<env>.enc.yaml`
6. Set `tags.env` in `terraform.<env>.tfvars` to the same `<env>`; the stack reads `sops/${var.tags.env}.enc.yaml`.

## Edit

```sh
export AWS_PROFILE=<profile of the account>
sops edit terraform/monitor/sops/<env>.enc.yaml
```

`sops edit` keeps the file encrypted on disk. Do not decrypt to a file.

## Access

Who may encrypt and decrypt is granted by IAM policies on the key (`kms:Encrypt`, `kms:Decrypt`, `kms:DescribeKey`), for people and for the CI role that runs `terraform plan/apply`.

## State

The values are stored in the Terraform state (marked sensitive, not hidden). Keep the state backend encrypted and access-controlled.
