# Automation Envelope

For automation-path runs. Load on the automation path — see SKILL.md Reference Files Guide.

## Constraints

The caller injects `## Constraints` after the detect JSON in the assembled prompt. Read:

| Field                | Type    | Description                                                                                    |
| -------------------- | ------- | ---------------------------------------------------------------------------------------------- |
| `agent_edit_allowed` | boolean | `false` — survey shape only; do not write files. `true` — write tests and emit the apply shape |
| `agent_edit_target`  | string  | `fix` when `agent_edit_allowed: true` for this skill (`report` is invalid here)                |
| `Allowed paths`      | string  | Allowlist globs from the caller                                                                |

The skill branches on `agent_edit_allowed` and `agent_edit_target` only. Denylist is enforced by the automation checker — see [category-scope.md](category-scope.md).

Example (survey):

```text
## Constraints
agent_edit_allowed: false
Allowed paths: test/**
```

Example (apply):

```text
## Constraints
agent_edit_allowed: true
agent_edit_target: fix
Allowed paths: test/**
```

## PR body synthesis

Use [common-output-format.md](common-output-format.md). At synthesis, load:

| `agent_edit_allowed` | Template                            |
| -------------------- | ----------------------------------- |
| `false`              | `assets/pr-body-template-survey.md` |
| `true`               | `assets/pr-body-template.md`        |

When `agent_edit_allowed: true` but the run emits the survey shape (`agent_edit_target` mismatch), use `assets/pr-body-template-survey.md`.

PR body rules:

- Top-level `## Overview`, `## Summary`, and `## Verification` (apply only).
- Under Summary use `### Candidates` (survey) or `### Changes` and `### Deferred` (apply). Use `### Deferred`, not `### Skipped`.
- **Overview contract:** trigger → substance → action. Name the target file and the behaviors covered. Write enough for a reviewer to understand without opening the diff.
- **Links:** At synthesis, read [category-pr-body-links.md](category-pr-body-links.md).
- **List vs table:** one item → bullet list; two or more rows or multiple columns → markdown table; omit empty `###` headings
- **Summary content to omit:** `**Outcome:**` one-liners (except the no-edit [Watch marker](common-output-format.md#watch-marker-no-edit-runs)), `### Suggested next action`, top-level `## Changes`, `### Validation` inside Summary (use `## Verification`)
- Reconcile `### Changes` and `### Deferred` with `git diff --name-only` before synthesis. A path MUST NOT appear in both. Every path in the diff MUST appear in Changes.

The caller extracts Overview, Summary, and Verification (when present) from the agent report for PR body composition.

## Session Metrics

Append `## Session Metrics` with the target, number of tests added, and files read.
