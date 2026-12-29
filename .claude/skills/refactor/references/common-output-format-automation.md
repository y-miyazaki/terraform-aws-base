# Refactor Automation Report Format

Use when detect JSON (`hints[]`) is present on the automation path. Interactive runs use [common-output-format.md](common-output-format.md).

Branch on `agent_edit_allowed` from `## Constraints` — see [category-automation-envelope.md](category-automation-envelope.md). Do not branch on other caller metadata.

## Session report (checker / logs)

Always emit for automation runs. Append `## Session Metrics` per [category-automation-envelope.md](category-automation-envelope.md):

| Field              | Value                     |
| ------------------ | ------------------------- |
| agent_edit_allowed | <true\|false>             |
| Commit range       | <commit_range or "n/a">   |
| Hints assessed     | <count>                   |
| Candidates         | <count>                   |
| Applied            | <count or "0">            |
| Outcome            | <one-line checker result> |

## PR body templates

| `agent_edit_allowed` | Template asset                      | Summary subsections                    |
| -------------------- | ----------------------------------- | -------------------------------------- |
| `false`              | `assets/pr-body-template-survey.md` | `### Candidates`, optional `### Watch` |
| `true`               | `assets/pr-body-template.md`        | `### Changes`, optional `### Deferred` |

At synthesis time, load the template for resolved `agent_edit_allowed` and emit **exactly**:

1. `## Overview`
2. `## Summary` (subsections per template — **do not mix survey and apply subsections**)
3. `## Verification` — **apply only** (`agent_edit_allowed: true`); omit for survey-only

The caller extracts Overview, Summary, and Verification (when present) for PR body composition. Platform sections (for example failure context or run metadata) may be added by the caller.

## Survey PR body (`agent_edit_allowed: false`)

- Load `assets/pr-body-template-survey.md`
- **MUST NOT** include `### Changes`, `### Deferred`, or `## Verification`
- `### Candidates` required when candidates exist; `### Watch` optional

## Apply PR body (`agent_edit_allowed: true`)

- Load `assets/pr-body-template.md`
- **MUST NOT** include `### Candidates` or `### Watch` in final output
- `### Changes` required when branch diff is non-empty
- `## Verification` required when Phase B ran

## Watch marker (no-edit runs)

The loop does not count a Watch run toward its circuit breaker, and recognizes it only by this line, outside any table or code block:

```text
Outcome: watch
```

- Emit it when no file changed, you surveyed every hint, and nothing is left to do: no hint is worth a change, or the change is one this loop must not make (outside the allowlist, cross-boundary)
- Do not emit it when a hint may be fixable here but you could not fix it: survey not finished, cause not identified, a candidate reverted after its gate failed, or a tool call denied. That run counts as a failure

## Fixes / Deferred consistency (apply only)

**Deferred** means no fix remains in the working tree for that path.

| Rule               | Requirement                                                 |
| ------------------ | ----------------------------------------------------------- |
| Mutual exclusion   | A path MUST NOT appear in both **Changes** and **Deferred** |
| Git alignment      | Every path in `git diff` MUST have a **Changes** row        |
| Deferred = no edit | Revert edits to deferred paths before synthesis             |

Before PR synthesis, run `git diff --name-only` and reconcile **Changes** and **Deferred**.

## Rules

- Emit **Session Metrics** for checker/logs; PR body uses the `agent_edit_allowed`-specific template only.
- When `agent_edit_allowed` is `false`, use survey template; do not edit files.
- When `agent_edit_allowed` is `true`, survey all `hints[]` internally, apply all apply candidates, emit apply template once.
- Never claim verification passed when commands failed or were not run.
