# Test Gap Result Format

Deferred subsection name for this skill: `### Deferred` (not `### Skipped`).

## Survey result (`agent_edit_allowed: false`)

```markdown
# Test Gap Result

## Overview

<scan scope → candidate targets and why → no edits applied>

## Summary

### Candidates

| Target        | Evidence                | Suggested tests       | Priority              |
| ------------- | ----------------------- | --------------------- | --------------------- |
| <linked path> | <churn, no paired test> | <behaviors to assert> | high \| medium \| low |
```

Survey rules: MUST NOT include `### Changes`, `### Deferred`, or `## Verification`. Zero candidates: Overview explains the no-op and omits `### Candidates`.

## Apply result (`agent_edit_allowed: true`, `agent_edit_target: fix`)

```markdown
# Test Gap Result

## Overview

<trigger → target and reason (state the new reason if the path is in the ledger) → tests added>

## Summary

### Changes

| Target        | Gap                                              | Tests added                                            |
| ------------- | ------------------------------------------------ | ------------------------------------------------------ |
| <linked path> | <behavior that was untested and its spec source> | <test names or behaviors; mark characterization tests> |

### Deferred

| Target        | Reason                         |
| ------------- | ------------------------------ |
| <linked path> | <needs production change, etc> |

### Required Seams

| Seam                                    | Blocked targets | Proposed change                                                          |
| --------------------------------------- | --------------- | ------------------------------------------------------------------------ |
| <production change that unblocks tests> | <linked paths>  | <smallest change, for example extract a function or inject a dependency> |

## Verification

| Check                                                         | Result                            |
| ------------------------------------------------------------- | --------------------------------- |
| <test command; when not run, add the expected result and why> | <pass \| fail \| skip \| blocked> |
```

Several targets: Overview states the scope, the candidates found, and the number processed. `### Changes` has one row per processed target; `### Deferred` has one row per target not processed (reason: needs production change, tests failed, or `not processed`); `## Verification` has one row per target's test command, with the target named in the Check cell.

Required Seams is keyed by seam, not by target, and is omitted when empty: a production change that blocks several targets (for example an untestable entry point or a client constructor shared by packages) appears once, with every blocked target in one row; each blocked target's `### Deferred` row says `see Required Seams`. Suggest the change only — never make it.

Apply rules: omit empty `###` headings. Report `## Verification` results per HON-01 in [common-checklist.md](common-checklist.md).

- Verification `Result`: `pass` = the check ran and passed; `fail` = it ran and failed; `skip` = not run here because the caller or request says so; `blocked` = could not run (tool or input missing). State the reason in the Check cell for `skip` and `blocked`.

## Watch marker (no-edit runs)

The loop does not count a Watch run toward its circuit breaker, and recognizes it only by this line, outside any table or code block:

```text
Outcome: watch
```

- Emit it when no file changed, the survey completed, and no candidate is left: every target has tests or is excluded by the ledger
- Do not emit it when a candidate is left or the survey is incomplete: a test you could not write, the test layout not found, a tool call denied, a turn or spend cap hit, or the cause unknown. That run counts as a failure
