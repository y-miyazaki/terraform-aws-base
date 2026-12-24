# Issue Autofix Report Format

## Survey result (`agent_edit_allowed: false`)

No file edits. **Do not emit `### Changes`, `### Deferred`, or `## Verification`.**

```markdown
# Issue Autofix Result

## Overview

<Refs #N → root cause hypothesis → no edits applied>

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
- Reference the Issue as `Refs #<N>`; **MUST NOT** use a closing keyword (`Fixes`, `Closes`, `Resolves`)
- At synthesis on the automation path, load `assets/pr-body-template-survey.md`

## Apply result (`agent_edit_allowed: true`)

```markdown
# Issue Autofix Result

## Overview

<Issue #N → root cause → what changed; mention Fixes #N>

## Summary

### Changes

| Area   | What was wrong | What changed                         |
| ------ | -------------- | ------------------------------------ |
| <area> | <root cause>   | <linked path>: <minimal fix summary> |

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
- PR body / report **MUST** include the literal `Fixes #<N>` for the source Issue
- At synthesis on the automation path, load `assets/pr-body-template.md`
