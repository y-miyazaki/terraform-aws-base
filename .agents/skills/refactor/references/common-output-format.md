# Refactor Result Format

Use this structure for every interactive run. **Survey** (`agent_edit_allowed: false`) and **apply** (`agent_edit_allowed: true`) use **different** Summary shapes — do not mix them.

Internal depth tiers (`O1`/`O2`), intent labels, and Fowler technique names are for agent workflow only ([category-contract.md](category-contract.md), [category-techniques.md](category-techniques.md)). **Do not put them in user-facing output.**

Automation path PR bodies and Session Metrics: [category-automation-envelope.md](category-automation-envelope.md) and [common-output-format-automation.md](common-output-format-automation.md).

## Survey result (`agent_edit_allowed: false`)

No file edits. **Do not emit `### Changes`, `### Deferred`, or a Verification table.**

```markdown
# Refactor Result

## Overview

<scope surveyed → candidate count → no edits applied; 1–2 sentences>

## Summary

### Candidates

| Target                   | Evidence                  | Suggested approach             | Priority              |
| ------------------------ | ------------------------- | ------------------------------ | --------------------- |
| <linked path> `symbol()` | <plain-language evidence> | <plain-language fix direction> | high \| medium \| low |

### Watch

| Target        | Evidence                  | Why not now             |
| ------------- | ------------------------- | ----------------------- |
| <linked path> | <plain-language evidence> | <plain-language reason> |

### Architecture Proposal

<problem, candidate slices, phased plan, risks — architecture Phase A only; omit otherwise>
```

### Survey — section rules

| Section           | Rule                                                                                       |
| ----------------- | ------------------------------------------------------------------------------------------ |
| Overview          | State scope, candidate count, dominant targets by name, and that **no edits** were applied |
| `### Candidates`  | **Required** when any apply-worthy candidate exists; one row per candidate                 |
| `### Watch`       | Optional; out-of-scope, lint-only, cross-boundary, or weak-gate items                      |
| `### Changes`     | **MUST NOT** appear in survey-only output                                                  |
| `### Deferred`    | **MUST NOT** appear in survey-only output                                                  |
| `## Verification` | **MUST NOT** appear — no apply-phase checks ran                                            |
| Zero candidates   | Overview explains no-op; omit empty `### Candidates`                                       |

**Candidates columns:** **Suggested approach** = plain-language fix direction (not internal technique names). **Priority** = `high` \| `medium` \| `low` for human triage.

## Apply result (`agent_edit_allowed: true`)

Survey runs internally first; final output uses the **apply** shape. **Do not emit `### Candidates`** in the final report — reconcile into Changes and Deferred.

```markdown
# Refactor Result

## Overview

<candidates found → how many applied → 1–2 sentences>

## Summary

### Changes

| Target                   | What was wrong            | What changed                          |
| ------------------------ | ------------------------- | ------------------------------------- |
| <linked path> `symbol()` | <plain-language evidence> | <minimal behavior-preserving summary> |

### Deferred

| Target        | Why deferred            |
| ------------- | ----------------------- |
| <linked path> | <plain-language reason> |

## Verification

| Check                   | Result                            |
| ----------------------- | --------------------------------- |
| <command or skill name> | <pass \| fail \| skip \| blocked> |
```

### Apply — section rules

- Verification `Result`: `pass` = the check ran and passed; `fail` = it ran and failed; `skip` = not run here because the caller or request says so; `blocked` = could not run (tool or input missing). State the reason in the Check cell for `skip` and `blocked`.

  | Section          | Rule                                                               |
  | ---------------- | ------------------------------------------------------------------ |
  | Overview         | State candidates found and how many were applied (or why none)     |
  | `### Changes`    | **Required** when `git diff` is non-empty; one row per applied fix |
  | `### Deferred`   | Watch rows from survey plus apply-phase failures; omit when empty  |
  | `### Candidates` | **MUST NOT** appear in final apply output                          |
  | `### Watch`      | **MUST NOT** appear — fold watch items into **Deferred**           |
  | Verification     | **Required** when Phase B ran; list checks the agent already ran   |

### Apply — consistency

| Rule               | Requirement                                                 |
| ------------------ | ----------------------------------------------------------- |
| Mutual exclusion   | A path MUST NOT appear in both **Changes** and **Deferred** |
| Git alignment      | Every path in `git diff` MUST have a **Changes** row        |
| Deferred = no edit | Revert edits to deferred paths before the final report      |

Before emitting the result, run `git diff --name-only` and reconcile **Changes** and **Deferred**.

## Survey no-op (both modes)

When nothing actionable is found, emit the survey shape with Overview explaining the no-op — regardless of `agent_edit_allowed`, since no edits were made:

```markdown
# Refactor Result

## Overview

<why nothing actionable was found; 1–2 sentences>

## Summary

<no subsections, or a single sentence under Summary>
```

No `## Verification`, `### Changes`, or `### Deferred` in a no-op report.

## Session metrics (automation)

On the automation path, append `## Session Metrics` per [category-automation-envelope.md](category-automation-envelope.md).

## Rules (both modes)

- Always emit `## Overview` and `## Summary`.
- Do not emit Outcome lines, Suggested next action, or internal tier labels in interactive output.
- Do not claim verification passed when commands failed or were not run.
- Pick **one** result shape per run — survey-only **or** apply — never combine both shapes in one report.
