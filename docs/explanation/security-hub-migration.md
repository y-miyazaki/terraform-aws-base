# Security Hub (unified) Migration Policy

> Status: Proposed — 2026-12-03. Not implemented. Items marked "unverified" must be confirmed against the official documentation or the provider release before implementation.

## Background

AWS Security Hub is now split into two complementary services:

| Service                      | Role                                                                                                       | Managed by this repository today                                  |
| ---------------------------- | ---------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| Security Hub CSPM            | Security standards (FSBP, CIS, PCI DSS), controls, ASFF findings                                           | Yes (`security/securityhub`, `security/securityhub_organization`) |
| Security Hub (unified, "v2") | Correlates findings from CSPM, GuardDuty, Inspector and Macie into exposures; workflows; remediation plans | No                                                                |

CSPM findings are routed to the unified service automatically. Enabling the unified service without CSPM loses posture-based exposures, so both stay enabled. See [What are Security Hub and Security Hub CSPM?](https://docs.aws.amazon.com/securityhub/latest/userguide/what-are-securityhub-services.html).

## Policy

1. Keep the existing CSPM resources and tfvars unchanged. They remain the source of truth for standards and controls.
2. Add the unified Security Hub on top of CSPM; do not replace CSPM.
3. Terraform manages what the provider supports; console steps cover the rest (see below).
4. Enable per environment through `terraform.<env>.tfvars` after the audit stack is verified (audit account first, then member accounts).

## Terraform vs Console

| Step                                                  | Terraform                                                                      | Console / CLI                                           |
| ----------------------------------------------------- | ------------------------------------------------------------------------------ | ------------------------------------------------------- |
| Enable unified Security Hub per account and Region    | `aws_securityhub_account_v2` (provider >= 6.45.0; unverified minimum)          | Not needed                                              |
| Cross-Region aggregation                              | `aws_securityhub_aggregator_v2` (create before central configuration)          | Not needed                                              |
| Delegated administrator                               | Existing `aws_securityhub_organization_admin_account`                          | Verify it is the same account as for CSPM               |
| Organization-wide central configuration (auto-enable) | Organization policy `SECURITYHUB_POLICY` (provider support unverified)         | Configure in the management account if Terraform cannot |
| Opt-in features (for example network scanning)        | `aws_securityhub_feature_v2` (pull request only when last checked; unverified) | Enable in the console                                   |
| Integrations (GuardDuty, Inspector, Macie, Azure/GCP) | Not applicable                                                                 | Review in the console after enabling                    |
| Remediation plans, automation rules, response actions | Not managed                                                                    | Console                                                 |

Console steps are the reason this migration is not fully declarative. After each console change, record it in the change request so the next `terraform plan` is not mistaken for drift.

## Rollout Order

1. Update the AWS provider lower bound after confirming the release that contains the v2 resources.
2. Add module(s) under `modules/aws/security/` and tfvars blocks to `terraform.example.tfvars` and every environment.
3. Apply in `management/audit` (delegated administrator), then `base` per account.
4. Perform the console steps above and verify exposures appear for the three accounts.
5. Update [Security Coverage](../reference/security-coverage.md) and `docs/reference/security-hub-controls.md`.

## Open Points

- Cost: the unified service is billed separately from CSPM. Estimate before enabling in every account.
- Slack notification: the existing Security Hub CSPM findings notification path stays; decide separately whether exposures should also be notified.
- Control Tower: confirm that Control Tower-managed Security Hub settings do not conflict.
