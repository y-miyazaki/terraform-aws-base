---
name: changelog
description: >-
  Survey and update CHANGELOG.md from unreleased commits and undocumented
  releases. Use in conversation when the user asks to check, review, or update
  the changelog. Also the loop entry skill when automation supplies
  commit/release detect JSON. Interactive default is survey only; edit
  CHANGELOG.md when the request asks for changes to be made (for example fix,
  apply, or update) or automation sets agent_edit_allowed in Constraints.
argument-hint: "[all|range <ref>] [survey|apply]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "2.0.8"
---

**UTILITY SKILL** — changelog survey and patch, not release tagging.

## Input

| Argument           | Required | Values                                                                 | Default                                                        |
| ------------------ | -------- | ---------------------------------------------------------------------- | -------------------------------------------------------------- |
| `all\|range <ref>` | no       | `all` (commits up to the cap) or `range <ref>` (commits `<ref>..HEAD`) | `all`                                                          |
| `survey\|apply`    | no       | `survey` or `apply`                                                    | `survey`; `apply` when the request asks for changes (Workflow) |

Constraints for the interactive path: `## Constraints` or [category-scope.md](references/category-scope.md).

- **Automation (optional):** detect JSON in prompt — from a caller or optional skill detect script; not required for interactive runs. Read `agent_edit_allowed` and `agent_edit_target` from `## Constraints` per [category-automation-envelope.md](references/category-automation-envelope.md)

Path allowlist, when present, arrives in `## Constraints`.

## Output Specification

Changelog report per [common-output-format.md](references/common-output-format.md). Survey shape when `changelog_file` is not edited; apply shape when edited — within [category-scope.md](references/category-scope.md).

## Execution Scope

### USE FOR:

- Survey unreleased commits and undocumented releases; emit Candidates under `## [Unreleased]`
- Create `CHANGELOG.md` from the Keep a Changelog template when `changelog_exists` is false and edits are allowed
- Group detect `commits[]` into Keep a Changelog sections under `## [Unreleased]`
- Promote detect `releases[]` into `## [x.y.z] - date` sections and move matching bullets out of `## [Unreleased]`
- Preserve existing released version sections and formatting

### DO NOT USE FOR:

- Create git tags or cut releases in CI outside the changelog file
- Run detection when the caller already supplied complete detect JSON (automation path)

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [category-scope.md](references/category-scope.md) (always read)
- [category-detect-scope.md](references/category-detect-scope.md) (read on interactive path)
- [category-input-schema.md](references/category-input-schema.md) (read when detect JSON is present or the optional detect script is run)
- [category-automation-envelope.md](references/category-automation-envelope.md) (read on automation path)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)
- [category-pr-body-links.md](references/category-pr-body-links.md) (read when synthesizing the PR body)
- `assets/pr-body-template.md` and `assets/pr-body-template-survey.md` (read when synthesizing the PR body)

## Workflow

Resolve **agent_edit_allowed** before mapping commits:

| Source                                                                                                          | `agent_edit_allowed`                                                                                                                         |
| --------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Interactive — default: the request asks to look, check, triage, or survey, or only names the skill              | `false` — survey only; do not edit `changelog_file`                                                                                          |
| Interactive — the request asks for changes to be made (for example fix, apply, 修正して, 適用して, update, add) | `true`                                                                                                                                       |
| Interactive — follow-up after a survey asking to apply                                                          | `true`                                                                                                                                       |
| Automation — `## Constraints`                                                                                   | `agent_edit_allowed: true` or `agent_edit_allowed: false` from [category-automation-envelope.md](references/category-automation-envelope.md) |

When intent is unclear, survey and offer to apply — edits are harder to undo than a report.

When `agent_edit_allowed` is `true`, resolve `agent_edit_target`: on the **interactive** path use `fix` (this skill); on the **automation** path read `agent_edit_target` from `## Constraints`. Do not branch on other caller metadata outside `## Constraints`.

1. Resolve scope ([category-scope.md](references/category-scope.md)). Parse detect JSON when present; otherwise resolve the detect universe from the prompt ([category-detect-scope.md](references/category-detect-scope.md)), run this skill's optional detect script with the resolved `--scope` (default `all`), then Agent-complement beyond mechanical output; if tools for detect are unavailable, gather commits/releases from the user request and repository tools instead of silent no-op. Load [category-input-schema.md](references/category-input-schema.md) when parsing detect output. On detect script non-zero exit, read stdout and stop.
2. On the automation path, read [category-automation-envelope.md](references/category-automation-envelope.md) for Constraints, PR templates, and Session Metrics.
3. IF detect reports `skip` OR both `commits` and `releases` are empty after gathering → emit survey no-op per [common-output-format.md](references/common-output-format.md) (Overview explains no-op); on automation path append `## Session Metrics` per [category-automation-envelope.md](references/category-automation-envelope.md); stop.
4. Map commits and releases per [common-checklist.md](references/common-checklist.md). IF `agent_edit_allowed` is `true`, `agent_edit_target` is `fix`, and `changelog_file` already covers every commit and release → emit survey no-op as in step 3; on automation path add the [Watch marker](references/common-output-format.md#watch-marker-no-edit-runs) line when its conditions hold; stop.
5. IF `agent_edit_allowed` is `false` → emit survey shape with `### Candidates`; on automation path load `assets/pr-body-template-survey.md` at synthesis and append `## Session Metrics` per [category-automation-envelope.md](references/category-automation-envelope.md); stop — do not edit `changelog_file`.
6. ELSE IF `agent_edit_allowed` is `true` AND `agent_edit_target` is not `fix` → emit survey shape; note expected `agent_edit_target: fix` in Overview; stop — do not edit `changelog_file`.
7. ELSE (`agent_edit_allowed` is `true` AND `agent_edit_target` is `fix`) → first read the current `changelog_file` and copy its heading format, section order, and latest entries; then edit only `changelog_file` per [category-scope.md](references/category-scope.md); emit apply shape with `### Changes` and `## Verification`; on automation path load `assets/pr-body-template.md` at synthesis and append `## Session Metrics` per [category-automation-envelope.md](references/category-automation-envelope.md).

### Error Handling

| Condition                                                           | Severity    | Action                                                       |
| ------------------------------------------------------------------- | ----------- | ------------------------------------------------------------ |
| Detect script non-zero exit or `status: "error"` (when invoked)     | Fatal       | Read stdout; stop — do not treat as success-path detect JSON |
| `skip` or empty commits/releases                                    | Info        | Emit survey no-op (Overview explains no-op); stop            |
| `changelog_file` outside scope                                      | Recoverable | Defer; note in report                                        |
| Edit requested but `## Constraints` set `agent_edit_allowed: false` | Info        | Survey only; note that the caller Constraints disallow edits |
| `agent_edit_allowed` true with `agent_edit_target` not `fix`        | Recoverable | Survey only; note expected `agent_edit_target: fix`          |
| `changelog_exists` false and `agent_edit_allowed` is `true`         | Recoverable | Create Keep a Changelog template, then add bullets           |

### Examples

- Prompt: `Survey CHANGELOG gaps from unreleased commits`
- Result: Survey report per [references/common-output-format.md](references/common-output-format.md); edit `changelog_file` only when `agent_edit_allowed` is true.
