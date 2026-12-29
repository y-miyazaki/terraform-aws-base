# Documentation Triage Report Format

Automation-path report shapes. Interactive/hook runs use [common-output-format.md](common-output-format.md).

## Overview contract

Every run emits `## Overview` first. Write a complete plain-language summary — prefer useful detail over brevity.

| Element   | Include                                                                   |
| --------- | ------------------------------------------------------------------------- |
| Trigger   | Scan scope, workflow/job, or commit range                                 |
| Substance | Dominant categories, named files, or failure types — **not counts alone** |
| Action    | Recorded, fixed, deferred, or no edits                                    |

Omit level, commit SHAs, run URLs, and boilerplate.

## Survey-only result (`agent_edit_allowed: false`)

No file edits.

```markdown
# docs-updater Result

## Overview

<commit range → dominant doc drift by file/category → no edits applied>

## Summary

### Candidates

| Target        | Evidence                  | Suggested approach       | Priority              |
| ------------- | ------------------------- | ------------------------ | --------------------- |
| <linked path> | <stale/missing reference> | <plain-language fix dir> | high \| medium \| low |

### Watch

| Target | Evidence | Why not now |
| ------ | -------- | ----------- |
```

### Survey rules

| Rule              | Requirement                                          |
| ----------------- | ---------------------------------------------------- |
| `### Candidates`  | Required when any apply-worthy row exists            |
| `### Watch`       | Optional                                             |
| `### Changes`     | **MUST NOT** appear                                  |
| `### Deferred`    | **MUST NOT** appear                                  |
| `## Verification` | **MUST NOT** appear                                  |
| Zero candidates   | Overview explains no-op; omit empty `### Candidates` |

## Apply result (`agent_edit_allowed: true`)

```markdown
# docs-updater Result

## Overview

<what doc files were fixed vs deferred — name paths or drift types>

## Summary

### Changes

| Target        | What was wrong            | What changed            |
| ------------- | ------------------------- | ----------------------- |
| <linked path> | <stale/missing reference> | <minimal patch summary> |

### Deferred

| Target | Why deferred |
| ------ | ------------ |

## Verification

| Check                         | Result                            |
| ----------------------------- | --------------------------------- |
| <markdown lint or link check> | <pass \| fail \| skip \| blocked> |
```

### Apply rules

| Rule              | Requirement                                            |
| ----------------- | ------------------------------------------------------ |
| `### Changes`     | Required when `git diff` is non-empty                  |
| `### Deferred`    | Watch/skip rows plus apply failures; omit when empty   |
| `### Candidates`  | **MUST NOT** appear in final output                    |
| `### Watch`       | **MUST NOT** appear — fold into **Deferred**           |
| `## Verification` | Required when apply phase ran                          |
| Git alignment     | Reconcile with `git diff --name-only` before synthesis |

## Watch marker (no-edit runs)

The loop does not count a Watch run toward its circuit breaker, and recognizes it only by this line, outside any table or code block:

```text
Outcome: watch
```

- Emit it when no file changed, you checked every documentation file the detected changes can affect, and nothing is left to do: each touched statement matches its source, or needs an edit this loop must not make (outside the allowlist, a new document or section)
- Do not emit it when a statement may be wrong but you could not fix it: check not finished, statement not verifiable, an edit failed, or a tool call denied. That run counts as a failure

## Session metrics (checker / logs)

Separate from PR body. Emit after survey or apply work per [category-automation-envelope.md](category-automation-envelope.md):

```markdown
## Session Metrics

| Field              | Value                     |
| ------------------ | ------------------------- |
| agent_edit_allowed | <true\|false>             |
| Commit range       | <commit_range>            |
| Findings assessed  | <count>                   |
| Files modified     | <count>                   |
| Outcome            | <one-line checker result> |
```

## PR body templates

| `agent_edit_allowed` | Template                            |
| -------------------- | ----------------------------------- |
| `false`              | `assets/pr-body-template-survey.md` |
| `true`               | `assets/pr-body-template.md`        |

At synthesis, load the template for the resolved `agent_edit_allowed`. Emit **exactly** `## Overview`, `## Summary`, and `## Verification` (apply only).

## Fixes / Deferred consistency

**Deferred** means no fix remains in the working tree for that path. Reconcile with `git diff --name-only` before synthesis.
