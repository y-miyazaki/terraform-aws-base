# Changelog Report Format

Deferred subsection name for this skill: `### Skipped` (not `### Deferred`).

## Survey result (no file edits)

```markdown
# Changelog Result

## Overview

<commit range → which conventional commits/releases would be recorded → no edits applied>

## Summary

### Candidates

| Commit       | Type   | Evidence  | Suggested approach  | Priority              |
| ------------ | ------ | --------- | ------------------- | --------------------- |
| <linked sha> | <type> | <subject> | <Unreleased bullet> | high \| medium \| low |

### Skipped

| Commit | Why skipped |
| ------ | ----------- |
```

### Survey rules

- **MUST NOT** include `### Changes` or `## Verification`
- Zero candidates — Overview explains no-op; omit empty `### Candidates`

## Apply result (`changelog_file` edited)

```markdown
# Changelog Result

## Overview

<which commits/releases were added to CHANGELOG — name types and sections>

## Summary

### Changes

| Commit       | Type   | Entry                                |
| ------------ | ------ | ------------------------------------ |
| <linked sha> | <type> | <Unreleased bullet added or updated> |

### Skipped

| Commit | Why skipped |
| ------ | ----------- |

## Verification

| Check                    | Result                                                                   |
| ------------------------ | ------------------------------------------------------------------------ |
| `CHANGELOG.md` structure | <pass \| fail \| skip \| blocked — per STRUCT-01 in common-checklist.md> |
```

### Apply rules

- **MUST NOT** include `### Candidates` in final output
- Reconcile `### Changes` with `git diff --name-only` before synthesis
- Verification `Result`: `pass` = the check ran and passed; `fail` = it ran and failed; `skip` = not run here because the caller or request says so; `blocked` = could not run (tool or input missing). State the reason in the Check cell for `skip` and `blocked`.

## Watch marker (no-edit runs)

The loop does not count a Watch run toward its circuit breaker, and recognizes it only by this line, outside any table or code block:

```text
Outcome: watch
```

- Emit it when no file changed, you checked every commit and release in the input, and nothing is left to do: each one is already documented, or does not belong in the changelog
- Do not emit it when an entry may be missing but you could not add it: check not finished, cause not identified, an edit failed, or a tool call denied. That run counts as a failure

## Session metrics (automation)

On the automation path, append `## Session Metrics` per [category-automation-envelope.md](category-automation-envelope.md).

## Overview (skill-specific)

**Good (survey):** `Processed 4 conventional commits since abc..def; would add 3 Unreleased bullets under Changed; no file edits applied.`

**Good (apply):** `Added 3 Unreleased bullets under Changed and promoted v1.8.16 from detect releases[].`

**Bad:** `Changelog run finished.`
