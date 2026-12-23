# Technical Debt Result Format

Deferred subsection name for this skill: `### Deferred` (not `### Skipped`).

Category and severity rules: [category-debt-taxonomy.md](category-debt-taxonomy.md).

## Survey result (`agent_edit_allowed: false`)

No file edits. **Do not write `agent_report_file`.** **Do not emit `### Changes`, `### Deferred`, or `## Verification`.**

```markdown
# Technical Debt Result

## Overview

<scan scope → dominant categories/files found → no edits applied; name substance, not counts only>

## Summary

### Candidates

| Target               | Category   | Evidence            | Suggested approach         | Delegate                                       | Priority              |
| -------------------- | ---------- | ------------------- | -------------------------- | ---------------------------------------------- | --------------------- |
| <linked path>:<line> | <category> | <snippet or metric> | <plain-language direction> | self \| refactor \| docs-updater \| human \| — | high \| medium \| low |

### Watch

| Target | Evidence | Why not now |
| ------ | -------- | ----------- |
```

### Survey rules

- **MUST NOT** include `### Changes`, `### Deferred`, or `## Verification`
- Zero candidates — Overview explains no-op; omit empty `### Candidates`
- Signals rejected as not debt (Dismissed in the taxonomy) get no row; Overview names how many and why (for example `5 TODO markers in test fixtures dismissed`)
- **Delegate:** `self` = closed-set apply candidate; `refactor` = structural; `docs-updater` = doc drift; `human` = security or judgment; `—` = report-only

## Apply result (`agent_edit_allowed: true`)

Survey runs internally first; final output uses apply shape. Write `agent_report_file` within allowlist. Interactive runs with no report path write no report file: omit the report row from `### Changes` and say so in Overview.

```markdown
# Technical Debt Result

## Overview

<scope → what was recorded/fixed by category or file → deferrals; name substance>

## Summary

### Changes

| Target        | What was wrong | What changed                    |
| ------------- | -------------- | ------------------------------- |
| <linked path> | <finding gap>  | <report recorded>               |
| <linked path> | <debt fact>    | <minimal closed-set fix if any> |

### Deferred

| Target | Why deferred |
| ------ | ------------ |

## Verification

| Check          | Result                            |
| -------------- | --------------------------------- |
| Detect sensors | <pass \| fail \| skip \| blocked> |
```

### Apply rules

- **MUST NOT** include `### Candidates` in final output
- Fold Watch + non-applied candidates into `### Deferred`; omit when empty
- Reconcile `### Changes` with `git diff --name-only` before synthesis
- Verification `Result`: `pass` = the check ran and passed; `fail` = it ran and failed; `skip` = not run here because the caller or request says so; `blocked` = could not run (tool or input missing). State the reason in the Check cell for `skip` and `blocked`.

## Session metrics (automation)

On the automation path, append `## Session Metrics` per [category-automation-envelope.md](category-automation-envelope.md).

## Persisted report file (`agent_edit_allowed: true` only)

Write `agent_report_file` (path from detect JSON or `## Constraints`) with extended tables (Resolved Since Previous, Report Outcome). PR Summary uses apply/survey shape only — not a copy of the full persisted file.

```markdown
# Technical Debt Report — YYYY-MM-DD

## Scope

- **Commit range:** <commit_range>
- **Previous report:** <previous_report or "None">
- **Signals:** <count>
- **Hotspots:** <count>

## Critical

| ID  | Category | Locations | Kind | Evidence | Effort | Recommendation | Delegate |
| --- | -------- | --------- | ---- | -------- | ------ | -------------- | -------- |

## High-Priority

| ID | Category | Locations | Kind | Evidence | Effort | Recommendation | Delegate |

## Watch

| ID | Category | Locations | Reason |

## Dismissed

| Locations | Kind | Why it is not debt |

## Resolved Since Previous

- <ID and item, or "None">

## Report Outcome

- **Findings (Critical + High):** <count>
- **Watch:** <count>
- **Dismissed:** <count>
- **Truncated:** <yes/no>
- **Outcome:** <one-line>
```

### Persisted report rules

The reader acts on a row only when they can open it, confirm it, and size it; these rules keep each row that way.

- **One row per root cause.** Repeats of one problem (the same dead upstream URL in three docs, the same marker theme across files) are one row whose `Locations` lists every `path:line`; keep problems that need different fixes in separate rows. Why: three rows for one fix triple the review cost and hide the real count.
- **ID** is `TD-<nnn>`. Reuse the ID of the matching previous finding (EVID-02 identity); a new finding takes the next unused number. Why: IDs let people discuss and track a finding across runs.
- **Effort** is the size of the fix: `S` one place, `M` several files in one module, `L` crosses modules or needs a migration.
- **Nature** (when set per the taxonomy) goes at the end of `Evidence` as `(nature: <label>)`; there is no column for it.
- **Delegate** uses the survey Delegate values; do not bury it in `Recommendation`.
- **Watch holds real debt only** (low urgency, or evidence needs human judgment). A signal or hotspot you inspected and rejected — a test fixture or example, a placeholder, churn from automated updates — goes to `## Dismissed` with the reason. Why: false positives in Watch inflate the debt count and get re-triaged every run; Dismissed records that someone looked.
- **Every signal and hotspot lands in exactly one row** of Critical, High-Priority, Watch, or Dismissed (grouped rows count once per member). Before writing, check that none is missing.
- **Empty section:** write `None` under the heading instead of an empty table.

## Rules

- Pick **one** result shape per run — survey-only **or** apply.
- Cap Critical + High-Priority per SCOPE-01 in [common-checklist.md](common-checklist.md).
- Every row of a table with a `Category` column (survey `### Candidates`; persisted Critical / High-Priority / Watch) must include `Category` from the taxonomy. Persisted `## Dismissed` rows carry no category.

## Overview (skill-specific)

**Good (survey):** `Debt scan over abc..def found broken links in docs/guide and pin drift in package.json; 3 TODO markers logged as Watch and 9 in test fixtures dismissed; no edits applied.`

**Good (apply):** `Recorded 2 High documentation findings in reports/tech-debt/2026-07-23.md and fixed a broken link in docs/guide/overview.md; deferred one architecture hotspot to refactor.`

**Bad:** `Technical debt run finished.`
