# PR Revise Report Format

## Survey result (`agent_edit_allowed: false`)

No file edits. **Do not emit `### Changes`, `### Deferred`, or `## Verification`.**

```markdown
# PR Revise Result

## Overview

<PR #N → feedback summarized → no edits applied>

## Summary

### Candidates

| Target        | Evidence | Suggested approach | Priority              |
| ------------- | -------- | ------------------ | --------------------- |
| <linked path> | …        | …                  | high \| medium \| low |

### Watch

| Target | Evidence | Why not now |
| ------ | -------- | ----------- |
```

### Survey rules

- **MUST NOT** include `### Changes`, `### Deferred`, or `## Verification`
- Zero candidates — Overview explains no-op; omit empty `### Candidates`
- At synthesis on the automation path, load `assets/pr-body-template-survey.md`

## Apply result (`agent_edit_allowed: true`)

```markdown
# PR Revise Result

## Overview

<PR #N → feedback addressed → what changed>

## Summary

### Changes

| Area   | Feedback addressed | What changed                         |
| ------ | ------------------ | ------------------------------------ |
| <area> | <review point>     | <linked path>: <minimal fix summary> |

### Deferred

| Area | Why deferred            |
| ---- | ----------------------- |
| —    | <plain-language reason> |

## Verification

| Check         | Result                            |
| ------------- | --------------------------------- |
| <command run> | <pass \| fail \| skip \| blocked> |
```

### Apply rules

- Verification `Result`: `pass` = the check ran and passed; `fail` = it ran and failed; `skip` = not run here because the caller or request says so; `blocked` = could not run (tool or input missing). State the reason in the Check cell for `skip` and `blocked`.
- At synthesis on the automation path, load `assets/pr-body-template.md`
