# CI Sweeper Triage Report Format

## Survey result (`agent_edit_allowed: false`)

No file edits. **Do not emit `### Changes`, `### Deferred`, or `## Verification`.**

```markdown
# CI Sweeper Result

## Overview

<which workflow/job failed → root cause by name → no edits applied>

## Summary

### Candidates

| Target                           | Evidence           | Suggested approach       | Priority              |
| -------------------------------- | ------------------ | ------------------------ | --------------------- |
| <linked workflow> / <linked job> | <from log_excerpt> | <plain-language fix dir> | high \| medium \| low |

### Watch

| Target                           | Evidence | Why not now                                |
| -------------------------------- | -------- | ------------------------------------------ |
| <linked workflow> / <linked job> | <reason> | flake \| infra \| env \| >5 files \| human |
```

### Survey rules

- **MUST NOT** include `### Changes`, `### Deferred`, or `## Verification`
- Zero candidates — Overview explains no-op; omit empty `### Candidates`

## Apply result (`agent_edit_allowed: true`)

```markdown
# CI Sweeper Result

## Overview

<which failures were fixed vs deferred — name workflow/job and cause>

## Summary

### Changes

| Target                           | What was wrong | What changed                         |
| -------------------------------- | -------------- | ------------------------------------ |
| <linked workflow> / <linked job> | <root cause>   | <linked path>: <minimal fix summary> |

### Deferred

| Target                           | Why deferred            |
| -------------------------------- | ----------------------- |
| <linked workflow> / <linked job> | <plain-language reason> |

## Verification

| Check         | Result                            |
| ------------- | --------------------------------- |
| <command run> | <pass \| fail \| skip \| blocked> |
```

### Apply rules

- Verification `Result`: `pass` = the check ran and passed; `fail` = it ran and failed; `skip` = not run here because the caller or request says so; `blocked` = could not run (tool or input missing). State the reason in the Check cell for `skip` and `blocked`.
- **MUST NOT** include `### Candidates` or `### Watch` in final output
- Watch-class failures ([CLASS-01](common-checklist.md#class-01-failure-type-routing)) and deferred regressions go under `### Deferred`
- Reconcile `### Changes` and `### Deferred` with `git diff --name-only` before synthesis

## Watch marker (no-edit runs)

The loop does not count a Watch run toward its circuit breaker, and recognizes it only by this line, outside any table or code block:

```text
Outcome: watch
```

- Emit it when no file changed and every failure needs no change from this loop: already resolved, flake, infra, env, or a fix this loop must not make (outside the allowlist, over the file cap)
- Do not emit it when a failure may be fixable here but you could not fix it: cause not identified, log incomplete, or a tool call denied. That run counts as a failure

## Session metrics (automation)

On the automation path, append `## Session Metrics` per [category-automation-envelope.md](category-automation-envelope.md).

## Overview (skill-specific)

| Element   | ci-sweeper content                                                               |
| --------- | -------------------------------------------------------------------------------- |
| Trigger   | Which workflow/job failed (name in Overview; links in Summary / Failure context) |
| Substance | Root cause in plain language — name the lint rule, file, or failure type         |
| Action    | What was fixed or deferred                                                       |

**Good (survey):** `CI failed on markdownlint MD001 in docs/foo.md; one regression candidate identified; no edits applied.`

**Good (apply):** `CI failed on markdownlint MD001 in docs/foo.md; fixed heading style in one file.`

**Bad:** `CI sweeper addressed actionable failures.`

## Rules

- Pick one shape per run — survey or apply — per `agent_edit_allowed` (SKILL.md Workflow) When edits are allowed, the survey shape is still used on an `agent_edit_target` mismatch and when every failure is Watch-class (`### Watch`).
