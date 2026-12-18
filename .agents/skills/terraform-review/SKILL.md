---
name: terraform-review
description: >-
  Review Terraform quality, security, and architecture decisions.
  Use when reviewing Terraform PRs requiring judgment beyond automated checks across modules and environments.
argument-hint: "[paths or globs] [PR number or URL]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "1.3.0"
---

## Input

| Argument           | Required                      | Values                                                                                       | Default                                          |
| ------------------ | ----------------------------- | -------------------------------------------------------------------------------------------- | ------------------------------------------------ |
| `paths or globs`   | Required unless a PR is given | One or more paths (files or directories) or glob patterns of Terraform `.tf`/`.tfvars` files | the PR's changed Terraform `.tf`/`.tfvars` files |
| `PR number or URL` | No                            | PR number or URL; a bare number resolves the repository from the working directory           | no PR context                                    |

- Validation output from the companion `terraform-validation` report or CI (optional): used to skip tool-detectable checks

## Output Specification

Return structured Markdown in accordance with [references/common-output-format.md](references/common-output-format.md). That file is the source of truth for the output contract.

Each issue must include file path with line reference (`<path>#L<line>`), risk summary, and remediation guidance.

## Execution Scope

- Apply review checklist from [references/common-checklist.md](references/common-checklist.md)
- Do not modify Terraform files or approve/merge PRs
- Scope includes Terraform only; Terragrunt files are out of scope.
- Scope assumes a single repository context.
- Scope is provider-agnostic unless a referenced checklist item states provider-specific constraints.

### USE FOR:

- reviewing Terraform PRs for security, architecture, and module design issues
- reviewing whole stacks or modules (no diff) for missing configuration, asymmetric settings, and failure paths that no one is notified about
- assessing cross-module risks and environment-specific concerns in Terraform changes

### DO NOT USE FOR:

- executing validation tools (`terraform fmt`, `terraform validate`, `tflint`, `trivy`)
- implementing new Terraform resources as code changes

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)
- [category-global.md](references/category-global.md) (always read)
- [category-security.md](references/category-security.md) (always read)
- [category-modules.md](references/category-modules.md) (always read)
- [category-state.md](references/category-state.md) (always read)
- [category-config.md](references/category-config.md) (always read)
- [category-integration.md](references/category-integration.md) (always read)
- [category-testing.md](references/category-testing.md) (always read)
- [category-ci-lint.md](references/category-ci-lint.md) (always read)
- [category-compliance.md](references/category-compliance.md) (always read)
- [category-cost.md](references/category-cost.md) (always read)
- [category-data-sources.md](references/category-data-sources.md) (always read)
- [category-dependency.md](references/category-dependency.md) (always read)
- [category-migration.md](references/category-migration.md) (always read)
- [category-naming.md](references/category-naming.md) (always read)
- [category-ordering.md](references/category-ordering.md) (always read)
- [category-outputs.md](references/category-outputs.md) (always read)
- [category-patterns.md](references/category-patterns.md) (always read)
- [category-performance.md](references/category-performance.md) (always read)
- [category-tagging.md](references/category-tagging.md) (always read)
- [category-tfvars.md](references/category-tfvars.md) (always read)
- [category-variables.md](references/category-variables.md) (always read)
- [category-versioning.md](references/category-versioning.md) (always read)

## Workflow

1. When a PR number or URL is given, read it with read-only `gh pr view <n>` and `gh pr diff <n>` (a bare number resolves the repository from the working directory). Read PR context and module scope. If PR context is unavailable, review file diffs only and defer PR-context-dependent checks.
2. If changed files contain no `.tf` or `.tfvars`, set `Status: skipped` in `## Checks Summary` with reason `no Terraform review target`.
3. Scope findings to changed files and hunks. Report violations in unchanged code outside the diff only under `## Expert Assessment`, not `## Issues`. For ad-hoc file review without a diff, treat the whole file as in scope.
4. Exclude generated files and vendored third-party code (for example `.terraform/` directories and `.terraform.lock.hcl`) from primary findings unless they introduce security-critical risk.
5. For very large PRs (>50 changed Terraform files), prioritize security/correctness checks first and defer low-risk style checks if evidence is insufficient.
6. When validation output (companion `terraform-validation` report or equivalent CI results) is supplied, do not re-report failures those tools detect: take the overlapping ItemID's status from the tool result, cite the tool, and spend the review on judgment checks. Category items with a validation `Note:` name the known overlaps.
7. Apply the full review checklist and collect failed/deferred items. For `CFG-*` checks, also look for what is **missing** per [category-config.md](references/category-config.md).
8. For every finding, search the repository for sibling occurrences of the same pattern (including the mirrored side of paired modules or stacks) and fill `Siblings` (`none found` when empty).
9. Before judging any resource or module call (arguments, defaults, required permissions, service behavior), read its documentation at the version pinned in the code, such as the Terraform Registry page for the provider resource or module. Do not decide from memory. When the documentation cannot be read, defer the check or report the claim under `Unverified`; never state it as fact.
10. If a referenced category file is missing, defer affected checks and note the missing file path.
11. Output required sections per [references/common-output-format.md](references/common-output-format.md). Order `## Issues` with `SEC-*` first, then correctness findings, then maintainability findings. For conflicting findings, prioritize the higher-severity category and document the conflict in `## Issues`.

### Error Handling

| Condition                                | Severity    | Action                                                                                                |
| ---------------------------------------- | ----------- | ----------------------------------------------------------------------------------------------------- |
| `common-checklist.md` unavailable        | Fatal       | Stop; report missing dependency                                                                       |
| `common-output-format.md` unavailable    | Recoverable | Note missing file; emit `## Checks Summary`, `## Checks (Failed/Deferred Only)`, and `## Issues` only |
| Changed files contain no `.tf`/`.tfvars` | Recoverable | Set `Status: skipped` in `## Checks Summary`; reason `no Terraform review target`                     |
| Referenced category file missing         | Recoverable | Defer affected checks; note missing file path                                                         |

### Examples

- Prompt: `Review this Terraform PR and return failed/deferred checks only`
- Result: Structured report per [references/common-output-format.md](references/common-output-format.md); do not run validators.
- Prompt: `Review this Terraform PR for security and module design`
- Result: Same output contract; evaluate from `.tf` source and PR context only — do not execute validator commands.
