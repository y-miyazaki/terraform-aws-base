---
name: refactor
description: >-
  Behavior-preserving structural refactors with verification gates. Use in
  conversation when surveying or applying structural refactors. Also the loop
  entry skill when automation supplies hints (duplication_block,
  oversized_unit). Interactive default is survey only; apply edits when the
  request asks for changes to be made (for example fix, apply, or update) or
  automation sets agent_edit_allowed in Constraints. Not for lint-only style,
  features, behavior-changing bugfixes, or upgrades.
argument-hint: "[paths, globs, or symbols] [survey|apply]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "2.8.8"
---

**UTILITY SKILL** — structural refactor survey and apply, not feature work.

## Input

| Argument                   | Required | Values                               | Default                                                        |
| -------------------------- | -------- | ------------------------------------ | -------------------------------------------------------------- |
| `paths, globs, or symbols` | no       | one or more paths, globs, or symbols | whole tracked tree (`REFACTOR_SCAN_GLOBS` filter when set)     |
| `survey\|apply`            | no       | `survey` or `apply`                  | `survey`; `apply` when the request asks for changes (Workflow) |

Constraints for the interactive path: `## Constraints` or [category-scope.md](references/category-scope.md).

- **Automation (optional):** detect JSON with `hints[]` in prompt — from a caller or optional skill detect script; not required for interactive runs. Read `agent_edit_allowed` and `agent_edit_target` from `## Constraints` per [category-automation-envelope.md](references/category-automation-envelope.md)

Path allowlist, when present, arrives in `## Constraints`.

## Output Specification

Refactor report per [common-output-format.md](references/common-output-format.md). Survey shape when no files are edited; apply shape when edited — within [category-scope.md](references/category-scope.md). Automation path: [common-output-format-automation.md](references/common-output-format-automation.md) and [category-automation-envelope.md](references/category-automation-envelope.md).

## Execution Scope

### USE FOR:

- Survey structural candidates; dedupe, extract/inline, clarify, shallow moves; automation hints; architecture Phase A/B; characterization tests

### DO NOT USE FOR:

- Lint/style-only; features/API/behavior fixes; cross-boundary apply; platform-wide architecture refactors; external debt-survey apply input

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [category-scope.md](references/category-scope.md) (always read)
- [category-contract.md](references/category-contract.md) (always read)
- [category-detect-scope.md](references/category-detect-scope.md) (read on interactive path)
- [category-verification.md](references/category-verification.md) (read when agent_edit_allowed is true)
- [category-techniques.md](references/category-techniques.md) (read when agent_edit_allowed is true)
- [category-input-schema.md](references/category-input-schema.md) (read when structured mode JSON, automation detect JSON, or the optional detect script is run)
- [category-automation-envelope.md](references/category-automation-envelope.md) (read on automation path)
- [common-output-format-automation.md](references/common-output-format-automation.md) (read on automation path)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)
- [category-pr-body-links.md](references/category-pr-body-links.md) (read when synthesizing the PR body)
- `assets/pr-body-template.md` and `assets/pr-body-template-survey.md` (read when synthesizing the PR body)

## Workflow

Phases, modes, depth tiers, and intent: [category-contract.md](references/category-contract.md). Self-check gates: [common-checklist.md](references/common-checklist.md).

Canonical sequence: resolve `agent_edit_allowed` → Phase A (discover/classify; emit only when stopping) → Phase B only when edit-authorized → emit **one** result shape (OUT-01).

Resolve **agent_edit_allowed** before Phase B. When structured JSON `mode` is present ([category-input-schema.md](references/category-input-schema.md)), it wins over the interactive rows: `survey` → `false`; `apply` → `true`. When Interactive structured JSON is present without `mode`, the schema default `survey` applies and the Interactive rows of the table are not consulted; the Automation `## Constraints` row still applies when present. Otherwise use the table. An imperative with a target ("refactor scripts/a.sh", "deduplicate these helpers") asks for changes; "use refactor on X" or "what could be refactored in X" only names the skill or asks to look, so it stays survey.

| Source                                                                                                          | `agent_edit_allowed`                                                                                                                         |
| --------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Interactive — default: the request asks to look, check, triage, or survey, or only names the skill              | `false` — survey only; do not edit files                                                                                                     |
| Interactive — the request asks for changes to be made (for example fix, apply, 修正して, 適用して, update, add) | `true`                                                                                                                                       |
| Interactive — follow-up after a survey asking to apply                                                          | `true`                                                                                                                                       |
| Automation — `## Constraints`                                                                                   | `agent_edit_allowed: true` or `agent_edit_allowed: false` from [category-automation-envelope.md](references/category-automation-envelope.md) |

When intent is unclear, survey and offer to apply — edits are harder to undo than a report.

When `agent_edit_allowed` is `true`, resolve `agent_edit_target`: interactive → `fix`; automation → from `## Constraints`. Do not branch on other caller metadata. Before Phase B, load [category-techniques.md](references/category-techniques.md).

Phase B runs only when `agent_edit_allowed` is `true` and `agent_edit_target` is `fix`. Architecture without `approved_slice` never enters Phase B (INTENT-02).

### Phase A — Survey (always)

Discover and classify only. Emit a final report from Phase A **only** when this run will not enter Phase B (see Interactive / Automation paths).

1. Resolve scope ([category-scope.md](references/category-scope.md)); parse structured/detect JSON when present ([category-input-schema.md](references/category-input-schema.md)).
2. Classify intent ([category-contract.md](references/category-contract.md)).
3. **Architecture without `approved_slice`:** emit survey shape with `### Architecture Proposal` only; stop (INTENT-02). Do **not** treat as zero-actionable no-op.
4. Discover candidates (SURVEY-01): structural → all in-scope; architecture Phase B → **only** the `approved_slice`. Read targets before classifying (SURVEY-03); route apply-worthy → Candidates, else → Watch (SURVEY-02).
5. Structural zero actionable → emit survey no-op per [common-output-format.md](references/common-output-format.md) (Overview explains no-op); on automation path add the [Watch marker](references/common-output-format-automation.md#watch-marker-no-edit-runs) line when its conditions hold, and Session Metrics; stop.

### Phase B — Apply (`agent_edit_allowed: true` and `agent_edit_target: fix`)

1. For each **apply** candidate: one technique ([category-techniques.md](references/category-techniques.md)); gate ([category-verification.md](references/category-verification.md)); on failure revert → Deferred; continue (APPLY-01).
2. Re-run gates on touched areas; emit apply shape; reconcile with `git diff --name-only` (OUT-01).

### Automation path (`hints[]` in detect JSON)

1. Parse detect JSON; read `agent_edit_allowed` / `agent_edit_target` from `## Constraints`.
2. Empty/`skip` → emit survey no-op per [common-output-format.md](references/common-output-format.md) (Overview explains no-op) + Session Metrics; stop.
3. Phase A on **all** `hints[]` (structural only — no architecture Phase A/B).
4. `agent_edit_allowed: false` or `agent_edit_target` ≠ `fix` → emit survey shape + Session Metrics (note expected `agent_edit_target: fix` when mismatched); no Phase B.
5. Else → Phase B; emit apply shape + Session Metrics ([category-automation-envelope.md](references/category-automation-envelope.md)).

### Interactive path

1. Resolve `agent_edit_allowed` (table above). Load [category-detect-scope.md](references/category-detect-scope.md).
2. Resolve universe from the prompt (default = `REFACTOR_SCAN_GLOBS` / skill defaults). If the user named paths/globs, pass them as `--paths` in step 3.
3. If detect JSON is absent, run `scripts/detect_refactor.sh` with the resolved scope (default `--scope all`; add `--paths <paths or globs>` when the user named any; set `REFACTOR_SCAN_GLOBS` for a temporary universe). On non-zero exit or `status: "error"`, read stdout and stop.
4. Phase A: classify every `hints[]` entry and Agent-complement structural candidates (read targets — SURVEY-03). Architecture without `approved_slice` stops inside Phase A step 3.
5. Empty detect alone is not a no-op if complement found apply-worthy or watch-worthy work.
6. `agent_edit_allowed: false` or `agent_edit_target` ≠ `fix` → emit survey shape; stop.
7. Else → Phase B; emit apply shape.

### Error Handling

| Condition                                                           | Severity    | Action                                                       |
| ------------------------------------------------------------------- | ----------- | ------------------------------------------------------------ |
| Detect script non-zero exit or `status: "error"` (when invoked)     | Fatal       | Read stdout; stop — do not treat as success-path detect JSON |
| Automation: empty/`skip`                                            | Info        | Emit survey no-op (Overview explains no-op); stop            |
| Survey: zero candidates                                             | Info        | Emit survey no-op (Overview explains no-op); stop            |
| Architecture request without slice                                  | Recoverable | Architecture proposal only; stop                             |
| Lint-primary or feature/API candidate                               | Recoverable | Watch on candidate; skip apply                               |
| Weak or failed gate for one candidate                               | Recoverable | Revert that candidate; Deferred; continue                    |
| Cross-boundary or out-of-scope target                               | Recoverable | Watch on candidate; skip apply                               |
| Edit requested but `## Constraints` set `agent_edit_allowed: false` | Info        | Survey only; note that the caller Constraints disallow edits |
| `agent_edit_allowed` true with `agent_edit_target` not `fix`        | Recoverable | Survey only; note expected `agent_edit_target: fix`          |

### Examples

- Prompt: `Survey structural refactor candidates in this package`
- Result: Survey report per [references/common-output-format.md](references/common-output-format.md); apply only when `agent_edit_allowed` is true, `agent_edit_target` is `fix`, and candidates are marked apply.
