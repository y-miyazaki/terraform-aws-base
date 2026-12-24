---
name: github-pr-review
description: >-
  Review a pull request once and write an evidence-backed review report (JSON)
  for a later step to post. Use in conversation when the user gives a PR URL or
  number and asks for a review. Also the L2 loop entry skill on newly opened
  PRs when detect JSON is supplied. Interactive default is survey only; write
  the report file when the request asks to write or produce it (or apply) or
  automation sets agent_edit_allowed in Constraints.
  Findings need a verbatim rule or criteria
  quote from the base commit, or a concrete bug in the diff. Never posts,
  approves, or edits source files; do not use to fix a PR (github-pr-revise).
argument-hint: "<PR number or URL> [survey|apply]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "0.1.1"
---

**UTILITY SKILL** — first-pass PR review that produces a report file; the platform renders and posts it.

## Input

| Argument           | Required | Values                                                                             | Default                                                                                          |
| ------------------ | -------- | ---------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `PR number or URL` | yes      | PR number or URL; a bare number resolves the repository from the working directory | —                                                                                                |
| `survey\|apply`    | no       | `survey` or `apply`                                                                | `survey`; `apply` when the request asks to write or produce the report file (Workflow edit gate) |

- **Automation:** detect JSON from `detect_pr_review.sh` with `result.pr_number`, `result.base_sha`, `result.head_sha`, `result.changed_files`, `result.report_path`, and `result.handoff_key`. Read `agent_edit_allowed` / `agent_edit_target` / `response_language` from `## Constraints`.
- **Interactive:** there is no detect JSON. Resolve SHAs with read-only `gh pr view <n> --json baseRefOid,headRefOid` (base = `baseRefOid`, head = `headRefOid`). Default: present findings in chat and write no file; when the user asks for a report file, write it to the path the user names.

## Output Specification

Report file schema and rendering: [common-output-format.md](references/common-output-format.md). Automation envelope: [category-automation-envelope.md](references/category-automation-envelope.md). Evidence and exclusion rules: [category-review-rules.md](references/category-review-rules.md).

## Execution Scope

### USE FOR:

- Reviewing the PR diff against agent instruction rules and domain review criteria that exist at the base commit
- Reporting generic correctness bugs that can be shown with a diff line and a concrete failing input or state
- Writing the review report to `result.report_path` when `agent_edit_target` is `report`

### DO NOT USE FOR:

- Fixing, committing, or pushing code (use `github-pr-revise`)
- Posting reviews or comments, approving, or requesting changes (the platform renders the report and posts one COMMENT review)
- Issue triage or lint, format, and secret scanning (hooks and CI already run these)

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [category-review-rules.md](references/category-review-rules.md) (always read)
- [category-input-schema.md](references/category-input-schema.md) (read when detect JSON is present)
- [category-automation-envelope.md](references/category-automation-envelope.md) (read on automation path)
- [category-pr-body-links.md](references/category-pr-body-links.md) (read when writing the report)
- `assets/report-template.json` (read when writing the report)
- `assets/review-body-template.md` (read when deciding which report fields reach the review body)
- `assets/inline-comment-template.md` (read when deciding which findings render as inline comments)

## Workflow

Resolve **agent_edit_allowed** before writing anything:

| Source                                                                                                                            | `agent_edit_allowed`                                                                                                                         |
| --------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Interactive — default: the request asks to look, check, triage, or survey, or only names the skill                                | `false` — survey only; write no file                                                                                                         |
| Interactive — the request asks to write or produce the report file (for example apply, write, save, 適用して, レポートを出力して) | `true` — write the report file                                                                                                               |
| Interactive — follow-up after a survey asking to apply                                                                            | `true`                                                                                                                                       |
| Automation — `## Constraints`                                                                                                     | `agent_edit_allowed: true` or `agent_edit_allowed: false` from [category-automation-envelope.md](references/category-automation-envelope.md) |

When intent is unclear, survey and offer to apply — edits are harder to undo than a report.

When `agent_edit_allowed` is `true`, resolve `agent_edit_target`: on the **interactive** path use `report`; on the **automation** path read `agent_edit_target` from `## Constraints`. Do not branch on other caller metadata outside `## Constraints`. The report file is the only file this skill may write.

1. Automation: read detect JSON per [category-input-schema.md](references/category-input-schema.md); if `skip: true` or `status: error`, report the reason and stop without writing a report. Interactive: resolve the PR from the user's URL or number and its SHAs with `gh pr view <n> --json baseRefOid,headRefOid`.
2. Confirm the PR's intent: read the PR title and body, linked Issues, and any related spec or design document. Record the result for `premises`.
3. Read the PR diff with `gh pr diff` and each changed file at base and head per [category-review-rules.md](references/category-review-rules.md) § Read rules at base.
4. Collect applicable rules and domain review criteria from the base commit per [category-review-rules.md](references/category-review-rules.md) § Read rules at base. Domain criteria are ID-tagged items in review references that exist in the consumer repository at the base commit (for example installed review skills' `references/category-*.md`); this skill ships none of its own. When none exist for a file type, use only `rule` and `bug` evidence for that file.
5. Draft findings limited to the three evidence kinds in [category-review-rules.md](references/category-review-rules.md). Exclude pre-existing problems and every item in the "do not report" list.
6. Drop findings you cannot support with evidence, and findings with low confidence.
7. Decide the response language per [Response language](references/category-review-rules.md#response-language). Automation: write the report as JSON to `result.report_path` following `assets/report-template.json`, and copy `head_sha` and `base_sha` from detect `result.head_sha` / `result.base_sha`; a missing or stale `head_sha` makes the platform refuse to post. Interactive: when `agent_edit_allowed` is `false`, present the findings in chat and write no file; when `agent_edit_allowed` is `true`, write the same JSON to the path the user names, with `head_sha` / `base_sha` from `gh pr view`.
8. Do not post. Do not run `gh pr review`, `gh pr comment`, `gh api` write calls, or any engine `--comment` option. `gh` is read-only here.

### Error Handling

| Condition                                              | Severity    | Action                                                                  |
| ------------------------------------------------------ | ----------- | ----------------------------------------------------------------------- |
| Detect `status: error`                                 | Fatal       | Stop; write no report                                                   |
| Detect `skip: true`                                    | Info        | Report skip reason; write no report                                     |
| `agent_edit_allowed: false`                            | Info        | Survey only; write no file                                              |
| `agent_edit_target` not `report`                       | Recoverable | Survey only; note expected `agent_edit_target: report`                  |
| PR intent cannot be read (body, Issue)                 | Recoverable | Record `none` in `premises`; keep only findings that stand on their own |
| Quote cannot be found verbatim at base                 | Recoverable | Drop the finding; do not paraphrase                                     |
| User asks to fix the PR code or implement the feedback | Info        | Write no file; point to `github-pr-revise` and stop                     |
