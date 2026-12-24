---
name: terraform-validation
description: >-
  Validate Terraform syntax, linting, and security with terraform fmt/validate, tflint, and trivy.
  Use when committing Terraform changes, running CI validation, or checking IaC security issues.
argument-hint: "[paths or globs] [--fix] [--changed-only] [--quiet|--verbose] [--check-order] [--order-alphabetical] [--order-meta-keys] [--generate-docs]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "1.0.1"
---

## Input

| Argument         | Required | Values                                                                                                                                                      | Default                                |
| ---------------- | -------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------- |
| `paths or globs` | No       | Directories or `.tf` files (a file selects its directory); shell globs expand before the script runs                                                        | The caller's current working directory |
| `--fix`          | No       | Flag                                                                                                                                                        | Off (read-only)                        |
| `--changed-only` | No       | Flag                                                                                                                                                        | Off                                    |
| `--quiet`        | No       | Suppress non-error output (stdout is discarded); errors and the final `VALIDATION_RESULT` block (stderr) are still printed; not combinable with `--verbose` | Off                                    |
| `--verbose`      | No       | Flag                                                                                                                                                        | Off                                    |

- Validation script (required): `<skill-dir>/scripts/validate.sh`, run with the repository root as the working directory; pass an explicit path when the working directory is not the project
- `--fix` (optional): rewrites formatting with `terraform fmt` (and argument order with `--check-order`)
- `--changed-only` (optional): validate only the modules (nearest directory with `.tf` files, scanned recursively; `terraform init`/`validate` still run only where `main.tf` exists) of `.tf`/`.tfvars`/`.hcl` files with uncommitted git changes (staged, unstaged, untracked); path arguments narrow the set; a module at the current directory means the whole tree; exits 0 with nothing checked when none changed
- `--check-order` (optional): run the argument order check (ORD-01) on top-level arguments of `resource`, `data`, `module`, `output`, and `variable` blocks; requires `python3` and the bundled `check_attr_order.py` helper next to `validate.sh`
- `--order-alphabetical` / `--order-meta-keys` (optional, require `--check-order`): opt-in repository conventions beyond the Terraform style guide. `--order-alphabetical` also requires A-Z order of ordinary arguments (and `locals` blocks); `--order-meta-keys` keeps `create`, `is_enabled` and `region` at the top of `resource`, `data` and `module` blocks. Off by default
- `--generate-docs` (optional): writes `README.md` in each Terraform module directory with `terraform-docs`; requires `terraform-docs`. Pass it only when the user asks for generated docs, because it changes files

## Output Specification

Return structured Markdown in accordance with [references/common-output-format.md](references/common-output-format.md). That file is the source of truth for the output contract.

Structured results in the script's order: tflint, terraform validate, terraform fmt, argument order (with `--check-order`), trivy (`trivy fs <target> --format table`).

## Execution Scope

- **Always use `scripts/validate.sh`** for comprehensive validation. Do not run individual commands.
- Script runs all checks in deterministic order and continues after a failing tool (no fail-fast).
- The trivy step runs `trivy fs` with trivy's default scanners (vulnerabilities and secrets) unless the repository configures trivy (for example a `trivy.yaml` that enables `misconfig`), and its findings do not fail the step. Report trivy findings as evidence for the reviewer; do not treat a passing trivy step as proof that no misconfigurations exist.
- **File changes:** `--fix` rewrites formatting (and argument order with `--check-order`); `--generate-docs` writes `README.md` files. In every run, `terraform init` also creates `.terraform/` and may write `.terraform.lock.hcl`. Do not modify files otherwise.
- Individual commands are for debugging only (see [references/common-individual-commands.md](references/common-individual-commands.md)).

### USE FOR:

- run Terraform syntax/lint/security checks before commit
- reproduce CI validation failures locally
- validate a scoped Terraform directory during iterative changes

### DO NOT USE FOR:

- perform design and architecture review
- implement Terraform resource changes as a primary task
- validate non-Terraform files

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)
- [common-individual-commands.md](references/common-individual-commands.md) (read on debugging)
- [category-security.md](references/category-security.md) (read when trivy reports findings)

## Workflow

1. From the repository root, run `bash <skill-dir>/scripts/validate.sh`.
2. For scoped runs, pass one or more target directories: `bash <skill-dir>/scripts/validate.sh <terraform-dir>`.
3. Use `--fix` for formatting corrections and `--verbose` for diagnostics.
4. Retry at most 2 times after fixes; if checks still fail, return blocking findings and stop.

### Error Handling

| Condition                                                                                                                         | Severity    | Action                                                                                                                       |
| --------------------------------------------------------------------------------------------------------------------------------- | ----------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `scripts/validate.sh` missing                                                                                                     | Fatal       | Stop; report missing script                                                                                                  |
| No `.tf` files under target path                                                                                                  | Info        | Report no reviewable Terraform; stop                                                                                         |
| Required binary missing (`terraform`, `tflint`, `trivy`; `python3` with `--check-order`; `terraform-docs` with `--generate-docs`) | Fatal       | Stop; report the missing binary; set `Status: ❌ FAIL`                                                                       |
| `--check-order` fails with `can't open file ... check_attr_order.py`                                                              | Fatal       | Broken skill installation (the helper is bundled): report argument order ❌ Fail with that cause, not as an ORD-01 violation |
| Single tool fails, others succeed                                                                                                 | Recoverable | Report every tool; mark the failed tool ❌ Fail with exit status                                                             |
| All tools fail                                                                                                                    | Fatal       | Set `Status: ❌ FAIL` with per-tool stderr summaries in `## Error Details`                                                   |
| `common-checklist.md` unavailable                                                                                                 | Fatal       | Stop; report missing dependency                                                                                              |
| `common-output-format.md` unavailable                                                                                             | Recoverable | Note missing file; emit `## Summary`, `## Tool Results`, and `## Error Details` only                                         |

### Examples

- Prompt: `Validate Terraform fmt, validate, tflint, and trivy`
- Command (from the repository root): `bash <skill-dir>/scripts/validate.sh`
- Result: Structured report per [references/common-output-format.md](references/common-output-format.md). Additional invocations: [common-individual-commands.md](references/common-individual-commands.md) (read on debugging).
