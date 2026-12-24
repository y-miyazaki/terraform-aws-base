---
name: github-actions-validation
description: >-
  Validate GitHub Actions workflows for syntax and security with ORD-01 map key order checks,
  actionlint, ghalint, and zizmor.
  Use when committing workflow changes, running CI validation, or checking workflow security issues.
argument-hint: "[paths or globs] [--changed-only] [--quiet|--verbose]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "1.1.0"
---

## Input

| Argument         | Required | Values                                                                                                                                                                                                                                 | Default                                                                               |
| ---------------- | -------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| `paths or globs` | No       | One or more YAML files or directories (the shell expands globs), relative to the current directory or absolute; scopes the ORD-01 map order check only (a path that does not exist, or a file that is not `.yml`/`.yaml`, is an error) | Git-tracked `.github/workflows/*.yml\|yaml` and `.github/actions/**/action.yml\|yaml` |
| `--changed-only` | No       | ORD-01 checks only YAML files with uncommitted git changes (staged, unstaged, untracked); narrowed by `paths`                                                                                                                          | Off                                                                                   |
| `--quiet`        | No       | Suppress non-error output; errors and the final `VALIDATION_RESULT` block (stderr) are still printed; not combinable with `--verbose`                                                                                                  | Off                                                                                   |
| `--verbose`      | No       | Enable verbose output                                                                                                                                                                                                                  | Off                                                                                   |

There is no `--fix`: no tool here rewrites files, so the option is rejected as unknown. actionlint, ghalint, and zizmor always scan the whole repository, whatever the paths or `--changed-only` (ghalint takes no path argument and reads `.github/workflows` of the repository root). With explicit paths, ORD-01 covers only the YAML files under them, so composite actions outside those paths are not checked. Untracked new files are checked by default only after `git add`; `--changed-only` includes them.

- Validation script (required): `<skill-dir>/scripts/validate.sh`, run with the repository root as the working directory
- zizmor network mode (optional environment variables): `ZIZMOR_OFFLINE=1` (or `true`) runs zizmor with `--offline`; `ZIZMOR_NO_ONLINE_AUDITS=1` (or `true`) runs it with `--no-online-audits`. With neither set, a failure to reach the GitHub API is retried with `--no-online-audits` and always logged as `WARN`; say in the report that online audits did not run

## Output Specification

Return structured Markdown in accordance with [references/common-output-format.md](references/common-output-format.md). That file is the source of truth for the output contract.

Structured validation results from four tools: ORD-01 map order → actionlint → ghalint → zizmor. Attribute evidence to the producing tool.

## Execution Scope

- **Always use `scripts/validate.sh`** for the pass/fail result. Run an individual tool command only to investigate a tool the script reported as failed (see [references/common-individual-commands.md](references/common-individual-commands.md)).
- Script executes all tools in order and stops at the first failing tool (fail-fast); later tools are reported as `⊘ Skipped`.

### USE FOR:

- validate workflow changes before commit or merge
- rerun CI-equivalent local checks for workflow failures
- verify syntax and security findings from validation tools

### DO NOT USE FOR:

- judge workflow architecture or operational policy quality
- edit workflow files unless the user asked for fixes (Workflow step 4)
- validate non-workflow YAML files

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)
- [common-individual-commands.md](references/common-individual-commands.md) (read on debugging)
- [category-security.md](references/category-security.md) (always read)

## Workflow

1. From the repository root, run `bash <skill-dir>/scripts/validate.sh` (or `bash <skill-dir>/scripts/validate.sh <paths>` / `--changed-only` to scope the ORD-01 check).
2. Parse script output and map results to checklist ItemIDs.
3. Report per-tool results (pass, fail, skipped) per [references/common-output-format.md](references/common-output-format.md).
4. If checks fail and the user asked for fixes, fix reported issues and rerun the same command; otherwise report the failures.
5. Retry at most 2 times after fixes; if checks still fail, return blocking findings and stop.

### Error Handling

| Condition                                                                | Severity    | Action                                                                                                                                                               |
| ------------------------------------------------------------------------ | ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A path argument does not exist or is neither a directory nor a YAML file | Fatal       | The script exits with `Path does not exist` or `Path is not a directory or YAML file`; pass YAML files or directories, relative to the current directory or absolute |
| `scripts/validate.sh` missing                                            | Fatal       | Stop; report missing script                                                                                                                                          |
| No workflow YAML under target path                                       | Info        | The script still runs every tool; report each tool's result as printed                                                                                               |
| python3 / actionlint / ghalint / zizmor missing                          | Fatal       | Stop; report the missing binary; set `Status: ❌ FAIL`                                                                                                               |
| A tool fails                                                             | Recoverable | Report earlier tools as passed, the failed tool ❌ Fail with exit status, later tools `⊘ Skipped`                                                                    |
| `common-checklist.md` unavailable                                        | Fatal       | Stop; report missing dependency                                                                                                                                      |
| `common-output-format.md` unavailable                                    | Recoverable | Note missing file; emit `## Summary`, `## Tool Results`, and `## Error Details` only                                                                                 |

### Examples

- Prompt: `Validate workflows and report only failed checks with ItemIDs`
- Command (from the repository root): `bash <skill-dir>/scripts/validate.sh`
- Result: Structured report per [references/common-output-format.md](references/common-output-format.md); attribute evidence to ORD-01, actionlint, ghalint, or zizmor.
