---
name: test-gap
description: >-
  Find under-tested code and add meaningful tests without changing production
  code or existing assertions. Use in conversation when the user asks to find
  missing tests, add tests for an under-tested script or package, or improve
  test coverage. Also the loop entry skill for scheduled runs when automation
  supplies detect JSON (hotspots, gaps, ledger). Interactive default is survey only;
  edit test files when the request asks for changes to be made (for example
  fix, apply, or update) or automation sets agent_edit_allowed in Constraints.
argument-hint: "[paths or globs] [survey|apply]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "1.1.1"
---

**UTILITY SKILL** — add tests for under-tested code; never change production code or weaken existing tests.

## Input

| Argument         | Required | Values                     | Default                                                        |
| ---------------- | -------- | -------------------------- | -------------------------------------------------------------- |
| `paths or globs` | no       | one or more paths or globs | churn-ranked hotspots from detect                              |
| `survey\|apply`  | no       | `survey` or `apply`        | `survey`; `apply` when the request asks for changes (Workflow) |

Constraints for the interactive path: `## Constraints` or [category-scope.md](references/category-scope.md).

- **Automation (optional):** detect JSON in the prompt (`hotspots[]`, `gaps[]`, `ledger.processed[]`) from a caller or the optional skill detect script; not required for interactive runs. Read `agent_edit_allowed` and `agent_edit_target` from `## Constraints` per [category-automation-envelope.md](references/category-automation-envelope.md). Detect never states that tests are missing — you select the target.

## Output Specification

Test-gap report per [common-output-format.md](references/common-output-format.md). Survey shape when no files are edited; apply shape when test files are edited — within [category-scope.md](references/category-scope.md). Load `assets/pr-body-template.md` (apply) or `assets/pr-body-template-survey.md` (survey) only at synthesis.

## Execution Scope

### USE FOR:

- Survey: rank under-tested targets (see Target selection) and report candidates
- Apply: add new test files or new test cases for every candidate in scope within the allowlist

### DO NOT USE FOR:

- Editing production code (except the temporary mutation of Apply step 5) or deleting, skipping, commenting out, or loosening existing tests ([category-scope.md](references/category-scope.md) Not allowed)
- CI repair (use `ci-sweeper`), structural refactors (use `refactor`), reports (use `tech-debt`)
- Editing caller state or ledger files (the caller owns them)

## Reference Files Guide

- [category-scope.md](references/category-scope.md) (always read)
- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [category-detect-scope.md](references/category-detect-scope.md) (read on interactive path)
- [category-input-schema.md](references/category-input-schema.md) (read when detect JSON is present or the optional detect script is run)
- [category-automation-envelope.md](references/category-automation-envelope.md) (read on automation path)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)
- [category-pr-body-links.md](references/category-pr-body-links.md) (read when synthesizing the PR body)
- `assets/pr-body-template.md` and `assets/pr-body-template-survey.md` (read when synthesizing the PR body)

## Workflow

Resolve **agent_edit_allowed** before selecting targets:

| Source                                                                                                          | `agent_edit_allowed`                                                                                                                         |
| --------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Interactive — default: the request asks to look, check, triage, or survey, or only names the skill              | `false` — survey only; do not edit files                                                                                                     |
| Interactive — the request asks for changes to be made (for example fix, apply, 修正して, 適用して, update, add) | `true`                                                                                                                                       |
| Interactive — follow-up after a survey asking to apply                                                          | `true`                                                                                                                                       |
| Automation — `## Constraints`                                                                                   | `agent_edit_allowed: true` or `agent_edit_allowed: false` from [category-automation-envelope.md](references/category-automation-envelope.md) |

When intent is unclear, survey and offer to apply — edits are harder to undo than a report.

When `agent_edit_allowed` is `true`, resolve `agent_edit_target`: on the **interactive** path use `fix` (this skill); on the **automation** path read `agent_edit_target` from `## Constraints`. Do not branch on other caller metadata outside `## Constraints`.

### Target selection

1. Parse detect JSON when present; otherwise resolve the detect universe from the prompt ([category-detect-scope.md](references/category-detect-scope.md)), run this skill's optional detect script `scripts/detect_test_gap.sh` (default `--scope all`; add `--paths <paths or globs>` when the user named any), then Agent-complement beyond its churn facts; if detect cannot run, gather candidates from the user request and repository tools instead of silent no-op. Load [category-input-schema.md](references/category-input-schema.md) when parsing detect output. On detect non-zero exit or `status: "error"`, read stdout and stop.
2. Discover the stack and test layout from the repository (existing test directories, CI config, repository agent rules). Do not assume a language. A caller may restrict the stack (for example to one test framework); when it does, the caller instructions win.
3. When the stack has a standard coverage tool, run it read-only over the scope when tests can be run here (write its output outside the repository, and remove any artifact it leaves in the working tree) and use the measured coverage as the ranking basis (detect can read an existing LCOV report through `TEST_GAP_COVERAGE_FILE`); detect reports facts only and never states that tests are missing. Candidate sources, in order: `gaps[]` entries of kind `coverage` (lowest line coverage first); `gaps[]` entries of kind `unpaired` (definition and limits: [category-input-schema.md](references/category-input-schema.md); confirm against the repository's test layout); files in `hotspots[]` (churn) without a matching test; public functions with no test.
4. `ledger.processed[]` lists test file paths. Exclude a target whose paired test file path appears there; adding another new test file for that same target also counts as selecting it again. Re-select it only with a stated new reason (for example the production file changed since), written in Overview. An `## Open Rejections` section, when the caller supplies one in the prompt (optional; it lists targets a reviewer rejected in an earlier run, with the reason), counts as a stated new reason for selecting a listed target again.
5. When the user named paths or globs, detect already limits `hotspots[]` and `gaps[]` through `--paths`; keep only complement candidates that match them too. A named path with no detect hit is still a target. A single named file is the primary target and is not re-ranked. Otherwise rank candidates: lowest measured coverage first when coverage was measured, then the highest churn and the clearest observable behavior.

### Edit gate

1. IF no candidate remains after selection → emit survey no-op per [common-output-format.md](references/common-output-format.md) (Overview explains no-op); on automation path add the [Watch marker](references/common-output-format.md#watch-marker-no-edit-runs) line when its conditions hold; stop.
2. IF `agent_edit_allowed` is `false` → go to Survey.
3. ELSE IF `agent_edit_target` is not `fix` → go to Survey; note expected `agent_edit_target: fix` in Overview.
4. ELSE → go to Apply.

### Survey

1. List the ranked candidates (one row each) under `### Candidates` with the behaviors each test should assert.
2. Emit the survey shape; stop — do not edit files.

### Apply

1. Process every ranked candidate in scope (Target size in [category-scope.md](references/category-scope.md)). Default: sequential — run steps 2–6 for a target before starting the next. With 6 or more targets in scope and subagent delegation available, delegate targets that have distinct test files and share no helper to parallel subagents; each runs steps 2–4 for its targets (tests only, no production edits) and returns its `### Changes` / `### Deferred` rows and its `### Required Seams` rows, and the parent merges them, then runs steps 5–7 serially once over all added files. Never run two targets that share a test file or helper in parallel. When the run cannot finish (context or time runs out), list each unprocessed candidate under `### Deferred` with reason `not processed`; the user or the next run continues from the ledger and the paired tests already added.
2. Read the target and its callers. Read the nearest existing tests and copy their layout, helpers, and naming.
3. Before writing, list the expected behaviors of the target from its spec sources (docs, comments, callers, existing tests, the unit's name and contract), not from tracing the implementation. Write tests that assert observable behavior: return values, side effects, error paths. A test that cannot fail is not acceptable; follow TEST-06 to TEST-08 in [common-checklist.md](references/common-checklist.md) (named break, independent expected values, no pinning of behavior that contradicts the spec).
4. Place files only within `Allowed paths` (interactive: the repository's existing test directories). Never edit production files, except the temporary mutation of step 5.
5. Prove each new test can fail. Run the repository's mutation-testing tool on the target when one exists. Otherwise, on the interactive path or when `Allowed paths` include the production file, apply one temporary mutation to the production code per test (flip a condition, drop a call, change a return value), run the test, and confirm it fails; then undo exactly that edit by reversing it (do not reset the file, which would discard changes you did not make) and confirm with `git diff --name-only` that no production file differs from before the mutation. A test that still passes under the mutation is rewritten to assert the behavior, or removed when no assertion can observe it. When the tests cannot be run here (step 6 sets Result `skip` or `blocked`), skip this step and say so in `## Verification`; the same applies when no mutation tool exists and `Allowed paths` exclude the production file.
6. Run the repository's existing test command for the new tests and report it in `## Verification` per HON-01 in [common-checklist.md](references/common-checklist.md).
7. Run the checks the repository defines for the added files (static analysis, security scan) unless its automation already runs them on save or stop, and the review gate its instructions require before hand-back; fix findings in the added tests and report each run under `## Verification`.
8. Emit the apply shape (one row per target in each table); reconcile `### Changes` / `### Deferred` with `git diff --name-only`.

On the automation path, append `## Session Metrics` per [category-automation-envelope.md](references/category-automation-envelope.md) at every stop.

### Error Handling

| Condition                                                           | Severity    | Action                                                                                           |
| ------------------------------------------------------------------- | ----------- | ------------------------------------------------------------------------------------------------ |
| Detect script non-zero exit or `status: "error"` (when invoked)     | Fatal       | Read stdout; stop — do not treat as success-path detect JSON                                     |
| No under-tested target outside the ledger                           | Info        | Emit survey no-op; do not write files                                                            |
| Edit requested but `## Constraints` set `agent_edit_allowed: false` | Info        | Survey only; note that the caller Constraints disallow edits                                     |
| `agent_edit_allowed` true with `agent_edit_target` not `fix`        | Recoverable | Survey only; note expected `agent_edit_target: fix`                                              |
| Target needs production changes to be testable                      | Recoverable | List it in `### Deferred`; continue with the next target                                         |
| Tests for a target fail and cannot be fixed in tests                | Recoverable | Remove only the tests you added for it, list it in `### Deferred`, continue with the next target |
| Path outside the allowlist                                          | Recoverable | List in `### Deferred`; do not edit                                                              |
| Unable to find the repository's test layout                         | Recoverable | Survey only; explain what is missing                                                             |

### Examples

- Prompt: `Find under-tested scripts in this repository`
- Result: Survey report per [references/common-output-format.md](references/common-output-format.md); add tests for every in-scope target only when `agent_edit_allowed` is true and `agent_edit_target` is `fix`.
