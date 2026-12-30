# Troubleshooting

Common issues and their resolutions for this Terraform baseline infrastructure repository.

## Terraform Init Fails with Backend Configuration Error

**Cause**: Missing or incorrect `.tfbackend` file for the target environment.

**Resolution**:

```sh
terraform init -backend-config=terraform.<env>.tfbackend
```

Ensure the S3 bucket specified in the backend file exists before initialization. State locking uses the S3 lock file (`use_lockfile = true`), so no DynamoDB table is needed.

**Prevention**: Always use the environment-specific backend file. Never run `terraform init` without `-backend-config`.

## Provider Version Constraint Conflict

**Cause**: Lock file (`.terraform.lock.hcl`) contains hashes for a different platform or outdated provider version.

**Resolution**:

```sh
rm .terraform.lock.hcl
terraform init -upgrade -backend-config=terraform.<env>.tfbackend
```

**Prevention**: Commit `.terraform.lock.hcl` and run `terraform init -upgrade` when intentionally updating providers.

## GuardDuty Detector Already Exists

**Cause**: A GuardDuty detector was created outside Terraform (e.g., via AWS Console or Control Tower). The `guardduty` module does not check for an existing detector, so creation fails.

**Resolution**:

1. Check existing detectors:

```sh
aws guardduty list-detectors --region <region>
```

2. If the detector should be managed by Terraform, import it:

```sh
terraform import -var-file=terraform.<env>.tfvars 'module.guardduty["<region>"].aws_guardduty_detector.this[0]' '<detector-id>@<region>'
```

The `@<region>` suffix is required for regions other than `region.primary`; without it, the AWS provider looks for the detector in the provider region.

3. If managed by Control Tower, set `control_tower.managed_services.guardduty = true` in tfvars.

**Prevention**: Set `control_tower` flags correctly before first apply.

## Access Analyzer Organization Analyzer Conflict

**Cause**: An organization-level Access Analyzer already exists (created by another account or manually). The `check_organization_analyzer.sh` script returns `exists: true`.

**Resolution**:

1. Identify the existing analyzer:

```sh
aws accessanalyzer list-analyzers --type ORGANIZATION --region <region>
```

2. If it should be managed by this Terraform, import it into the audit account state.
3. If managed externally, set `is_enabled = false` for Access Analyzer in the audit tfvars.

## Security Hub Finding: KMS Key Policy "isPublic: true"

**Cause**: CloudTrail KMS key uses `Principal: {"AWS": "*"}` with condition constraints. Access Analyzer flags this as public access.

**Resolution**: This is expected behavior. Archive the finding. See [Design Decisions](../explanation/design-decisions.md) for the KMS key policy rationale.

**Prevention**: Document expected findings in team runbooks and archive them systematically.

## Terraform Plan Shows Unexpected Resource Replacement

**Cause**: Changing certain immutable attributes (e.g., KMS key policy, Lambda runtime) forces resource recreation.

**Resolution**:

1. Review the plan output carefully for `# forces replacement` annotations.
2. If replacement is acceptable, proceed with apply.
3. If replacement is risky (e.g., KMS key deletion), use `lifecycle { prevent_destroy = true }` or adjust the change approach.

```sh
terraform plan -var-file=terraform.<env>.tfvars -out=plan.tfplan
terraform show plan.tfplan
```

## Lambda Function Deployment Package Not Found

**Cause**: A Go zip is missing from `lambda/outputs/`, or `node`, `npm` or `python3` is missing where Terraform runs (Terraform builds the `nodejs/` packages during `apply`).

**Resolution**:

```sh
ls lambda/outputs/*.zip
node --version && npm --version && python3 --version
cd terraform/<layer>
terraform apply -var-file=terraform.<env>.tfvars
```

**Prevention**: Keep the zips in `lambda/outputs/` committed, and install `node`, `npm` and `python3` where Terraform runs. See `nodejs/README.md`.

## Multi-Region Resource Duplication When Region is us-east-1

**Cause**: Central services (`main_central_*.tf`) should deploy once. If they accidentally use `for_each` over targets, resources get duplicated.

**Resolution**: For services that should only exist once, use `region = local.region_global` (us-east-1) instead of iterating over `var.region.targets` (e.g., Budgets Scheduler, Trusted Advisor Lambda). Regional services (`main_regional_*.tf`) use `for_each = toset(var.region.targets)` and deploy to all target regions — this is expected behavior, not duplication.

If a global service (Scheduler/Lambda) is accidentally deployed to multiple regions, verify the file uses `region = local.region_global` instead of iterating over targets.

## Slack Notifications Not Arriving

**Cause**: Incorrect Slack OAuthToken, ChannelID, or the Slack app has not been added to the target channel.

**Resolution**:

1. Verify the Slack app is installed in the workspace and added to the channel.
2. Confirm `slack.channel_id` (audit: `security_notification.slack_channel_id`) in tfvars and `slack.oauth_access_token` in `terraform/<stack>/sops/<env>.enc.yaml` (`sops decrypt`; the output shows the secret) are correct.
3. Check Lambda CloudWatch Logs for error messages:

```sh
aws logs filter-log-events \
  --log-group-name "/aws/lambda/<name_prefix>-<function>" \
  --start-time $(date -d '1 hour ago' +%s000)
```

**Prevention**: Test Slack integration in a non-production channel first.

## TFLint Recursive Fails with Module Errors

**Cause**: TFLint cannot resolve module sources without prior `terraform init`.

**Resolution**:

```sh
terraform init -backend-config=terraform.<env>.tfbackend
tflint --init
tflint --recursive
```

**Prevention**: Always run `terraform init` before linting in CI/CD pipelines.

## Cross-References

- [Terraform Specification](../reference/specification.md) — Validation and safety checks
- [Architecture Overview](../explanation/architecture.md) — Directory layout and multi-region pattern
- [Design Decisions](../explanation/design-decisions.md) — Rationale for expected Access Analyzer findings
