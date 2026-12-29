# Design Decisions

This document records key design decisions, rejected alternatives, and rationale for major patterns in this Terraform baseline repository.

## External Data Sources for Idempotency

Several modules use `data "external"` with shell scripts to check existing AWS resources before creation. This prevents conflicts with resources created outside Terraform (console, Control Tower, etc.).

### Access Analyzer Check Script

`modules/aws/security/access_analyzer/scripts/check_organization_analyzer.sh`

- Receives `region` and `analyzer_name` via stdin JSON (Terraform external data source query)
- Queries `aws accessanalyzer list-analyzers --type ORGANIZATION --region <region>`
- Excludes the Terraform-managed analyzer name from the count to prevent false positives
- Returns `{"exists": "true/false"}` to control resource creation
- Without the name exclusion, Terraform's own analyzer would trigger the skip logic on subsequent plans

### GuardDuty Detector Check

The `guardduty_organization` module looks up an existing detector with `data "aws_guardduty_detector"` rather than an external script, since the AWS provider supports this natively. The per-account `guardduty` module does not check for an existing detector.

## KMS Key Policy — CloudTrail Pattern

CloudTrail KMS keys use the AWS-recommended policy with `Principal: {"AWS": "*"}` constrained by:

- `kms:CallerAccount` — restricts to the owning account only
- `kms:EncryptionContext:aws:cloudtrail:arn` — restricts to CloudTrail decryption only

Source: [AWS CloudTrail KMS documentation](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/create-kms-key-policy-for-cloudtrail.html)

This pattern triggers Access Analyzer findings (`isPublic: true`) but is safe. These findings should be archived, not remediated.

## Access Analyzer Findings — Expected External Access

The following categories of Access Analyzer findings are expected in a typical deployment and should be archived:

| Category                      | Reason                                                                           |
| ----------------------------- | -------------------------------------------------------------------------------- |
| `AWSReservedSSO_*` roles      | AWS SSO/Identity Center trusts external IdP by design                            |
| OIDC GitHub Actions roles     | GitHub Actions OIDC federation — intentional                                     |
| Cognito OpenID Connect roles  | Cognito User Pool OIDC federation — intentional                                  |
| SAML federation roles         | External IdP (e.g., CloudGate UNO) federation — intentional                      |
| Cross-account S3 access roles | External service integration via AssumeRole — verify trust target                |
| IP-restricted S3 buckets      | `Principal: *` with `aws:SourceIp` condition — intentional external data receive |
| KMS keys (CloudTrail)         | CloudTrail decrypt policy with `kms:CallerAccount` condition (see above)         |

When investigating findings, check `~/.aws/config` or `aws organizations list-accounts` for account context.

## CloudWatch Log Group Centralization

Log retention is managed centrally via `cloudwatch_log_group` variable with per-service overrides, rather than per-Lambda configuration.

Priority order:

1. `cloudwatch_log_group.override.<service_name>.retention_in_days` (highest)
2. `cloudwatch_log_group.retention_in_days` (default)

## S3 Bucket Naming Convention

Receive buckets follow: `{env}-recieve-{account_id}` (note: "recieve" is a known typo of "receive", kept for backward compatibility).

## Terraform State Management

- Each root module has its own S3 backend with S3 native state locking (`use_lockfile = true`)
- Backend config in `terraform.{env}.tfbackend` files
- State files are per-directory, not per-workspace (workspaces are not used)

## Secrets in Git — SOPS

- Secret values (Slack tokens, signing secrets) are kept encrypted with SOPS in `terraform/<stack>/sops/` and read with `ephemeral "sops_file"`; tfvars hold no secret
- One KMS key per account (`alias/base-sops-key`) is created outside Terraform by `scripts/terraform/aws/init_sops_kms.sh`, because the stack decrypts the files at plan time and cannot own a key that must exist before the first plan
- The stacks read the SOPS files with `ephemeral "sops_file"` and write the values to Secrets Manager with write-only arguments, so the decrypted values never enter the state; the Lambda functions read the secrets at run time. The state backend must still stay encrypted and access-controlled
- `management/audit` has an empty scaffold only, because it has no secrets yet

See [Manage Secrets with SOPS](../how-to/manage-secrets-with-sops.md).

## Security Service Deployment Model

```text
Organization Root Account
  └── Delegated Admin: Audit Account
        ├── SecurityHub Organization (config policy + finding aggregator)
        ├── GuardDuty Organization (detector + feature config)
        ├── Macie Organization (auto-enable for organization members)
        ├── Inspector2 Organization (member association + enabler)
        └── Access Analyzer Organization (ORGANIZATION type analyzer)

Each Member Account (via base/ terraform):
  ├── SecurityHub (member, managed by org policy)
  ├── GuardDuty (member detector, managed by org config)
  ├── Macie (account-level enablement, managed by org config)
  ├── Config (recorder + rules)
  ├── Default VPC hardening
  ├── EBS default encryption + snapshot public access block
  ├── EC2 IMDSv2 enforcement (account-level default)
  ├── ECR basic scan type (AWS native)
  └── IAM password policy
```

## IMDSv2 Enforcement

EC2 Instance Metadata Service v2 is enforced at the account level via `aws_ec2_instance_metadata_defaults`. This sets `http_tokens = "required"` so all new EC2 instances default to IMDSv2 without needing per-instance configuration.

- Security Hub: EC2.8
- Applied per-region (default region + us-east-1)
- Existing instances are not affected; only new launches

## ECR Basic Scan Type

ECR account setting `BASIC_SCAN_TYPE_VERSION` is set to `AWS_NATIVE` to use AWS's native scanning technology. This is an account-level setting applied once per account (not per-region).

## Default Security Group — Lambda VPC

Lambda VPC modules use `manage_default_security_group = true` with empty ingress/egress rules. This ensures the default security group created by AWS has no rules, complying with Security Hub EC2.2. When `common_lambda.vpc.create_vpc = true`, Lambda functions do not use this default security group; they use a dedicated one (`aws_security_group.lambda_vpc`). With `create_vpc = false`, they use `common_lambda.vpc.exists`.

## Scope Boundaries — What This Repository Does NOT Manage

The following are intentionally out of scope for this baseline repository:

| Item                                   | Reason                                                               |
| -------------------------------------- | -------------------------------------------------------------------- |
| WAF / Shield                           | Project-specific rules; managed in application repositories          |
| VPC creation                           | Removed (`vpc/create` deleted); application repositories manage VPCs |
| Route 53 DNSSEC                        | Hosted Zone-specific; managed where Hosted Zones are defined         |
| ECR repository settings (scan_on_push) | Per-repository; managed in application repositories                  |

## Evaluated and Deferred AWS Features

AWS features that were evaluated and not adopted. Revisit when the trigger condition changes. Evaluated 2026-12-03; AWS-side facts come from AWS announcements and documentation and must be re-verified before adoption.

| Item                                                         | Decision    | Reason                                                                                                                                                                                                              | Revisit when                                                                                                                 |
| ------------------------------------------------------------ | ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| AWS Security Incident Response                               | Not adopted | Findings are already notified from GuardDuty to Slack through EventBridge and Lambda; triage would duplicate notices                                                                                                | Triage load or a need for 24/7 AWS response support appears                                                                  |
| AWS Certificate Manager Essentials / Pro                     | Not adopted | Organization-level plan costs $500/month (Essentials) or $2,000/month (Pro), which is too high for the scale here                                                                                                   | Certificate count or expiry incidents grow; Terraform support becomes stable                                                 |
| CloudTrail agent identity records (IAM for Agents)           | Deferred    | Preview. Logging only is acceptable if cost does not increase significantly                                                                                                                                         | General availability                                                                                                         |
| DevOps Agent connection by Organizations OU                  | Not adopted | Current primary/secondary account layout works; OU connection changes only which accounts are investigated                                                                                                          | Account count grows or the current layout becomes a maintenance burden                                                       |
| CloudWatch profiles / observations                           | Deferred    | Preview                                                                                                                                                                                                             | General availability                                                                                                         |
| STS `GetScopedCredentials`                                   | Deferred    | Needs changes in the consuming code, not in this repository's IAM                                                                                                                                                   | A concrete use case appears                                                                                                  |
| AWS WAF automated protection for LLM/MCP/A2A                 | No change   | The existing `metric_log_waf` filter matches `BLOCK` by `MANAGED_RULE_GROUP`; whether it covers the new protection is unverified                                                                                    | The new protection uses another `terminatingRuleType`                                                                        |
| GuardDuty findings export to S3 with `ExpectedBucketOwner`   | Not adopted | The setting protects only the GuardDuty export destination; it does not detect other services (CloudTrail, Config) writing to a bucket now owned by another account                                                 | A need to export GuardDuty findings to S3 arises for another reason                                                          |
| CloudTrail network activity events (`VpceAccessDenied` only) | Not adopted | The Control Tower organization trail records management events only and must not be modified; a dedicated trail would add a bucket, key and alarms. ECR is not an event source supported by network activity events | Data exfiltration through VPC endpoints becomes a concern; consider a dedicated trail in the accounts that own the endpoints |

Planned but blocked: account-level CloudWatch Logs retention policy (`aws_cloudwatch_log_account_policy` with `RETENTION_POLICY`). It waits for the AWS provider release; the placeholder is `terraform/base/main_regional_cloudwatch_logs_account_policy.tf`.
