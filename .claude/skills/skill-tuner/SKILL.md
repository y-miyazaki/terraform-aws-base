---
name: skill-tuner
description: >-
  Measure and improve an agent skill (SKILL.md and its references) against seeded-defect
  fixtures, keeping a change only when a deterministic scorer shows it helps. Use when the user
  asks to measure how well a review skill finds known defects, to prune or tighten a skill's
  rules, or to compare a skill with the bare model. Default is survey only (measure and report);
  edit the target skill when the request asks for changes to be made (for example improve,
  prune, apply, or tune).
argument-hint: "<skill name or dir> [fixtures dir] [runs <n>] [survey|apply]"
license: Apache-2.0
metadata:
  author: y-miyazaki
  version: "1.0.0"
---

**UTILITY SKILL** — improve a skill only on measured evidence; never trust a rewrite that was not re-measured.

## Input

| Argument            | Required | Values                                                                                                                                                                                                                                        | Default                                                                                                                                |
| ------------------- | -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| `skill name or dir` | yes      | skill name or directory with `SKILL.md` (and optional `references/`)                                                                                                                                                                          | —                                                                                                                                      |
| `fixtures dir`      | no       | directory holding `fixtures.json` and the fixture sources, in the format of [category-fixtures.md](references/category-fixtures.md); when `fixtures.json` is not directly in it, use `<dir>/<target skill directory basename>` if that exists | author the fixtures (workflow step 1) when absent or smaller than the sizes in [category-fixtures.md](references/category-fixtures.md) |
| `runs <n>`          | no       | `runs <n>`: runs per arm; fewer than 5 gives results that cannot separate a change from noise                                                                                                                                                 | `5`                                                                                                                                    |
| `survey\|apply`     | no       | `survey` measures and reports; `apply` runs the improvement loop and edits the target skill's `SKILL.md` and `references/` only                                                                                                               | `survey`                                                                                                                               |

## Output Specification

Return the report in [common-output-format.md](references/common-output-format.md). Survey mode reports metrics only. Apply mode adds the round ledger, the final decision, and the diff the user must review; the skill never commits, pushes, or merges.

## Execution Scope

- Run fresh-context executors on fixtures, score their findings with `scripts/tally.py`, and decide keep or revert from the scorer output only.
- Propose one change per round and re-measure it on the dev split.

### USE FOR:

- measure recall and false positives of a review skill against known defects
- find rules that do not change the result (candidates to delete)
- compare a skill with the bare model

### DO NOT USE FOR:

- author the fixtures' defects from the skill's own rules (fixtures come from real or mutated code, see [category-fixtures.md](references/category-fixtures.md))
- edit anything outside the target skill's `SKILL.md` and `references/`
- commit, push, or merge changes

## Reference Files Guide

- [common-checklist.md](references/common-checklist.md) (always read)
- [common-output-format.md](references/common-output-format.md) (always read)
- [category-measurement.md](references/category-measurement.md) (always read)
- [category-fixtures.md](references/category-fixtures.md) (read when fixtures must be created or validated)
- [common-troubleshooting.md](references/common-troubleshooting.md) (read on failure)

## Workflow

1. Resolve the target; if it is missing, stop per Error Handling. Resolve the fixtures: when they are missing or below the minimum sizes, author them as in the "Generating fixtures" section of [category-fixtures.md](references/category-fixtures.md), then ask the user to approve the fixture set once before measuring; reuse existing fixtures otherwise. Run `python3 scripts/tally.py score --help` to confirm the scorer runs.
2. Snapshot the target skill into a temporary work directory (`mktemp -d`): copy `SKILL.md` and `references/` only. Copy the fixture sources there with the `.txt` suffix removed. Keep both outside the target skill. In apply mode, `scripts/loop_state.py init --target <skill dir> --state <new or empty dir>` replaces this snapshot: it creates `snapshot/`, `kept/` and `trial/` copies and records the target; edit only `trial/` from here on.
3. Measure the baseline: run every arm on the **dev** split with fresh-context executors as in [category-measurement.md](references/category-measurement.md), then `tally.py score --split dev` per arm. With an agent CLI, `scripts/run_arms.py --executor-cmd <template>` does the whole step (prepare, run, retry once, score). In apply mode, `scripts/loop_state.py baseline` does this step for `kept/`. In survey mode, report and stop.
4. In apply mode, loop up to the round limit. Per round: read only the dev metrics and the dev findings; propose one change (order: delete, fix, move, add) and cite the run evidence; edit `trial/`; run `scripts/loop_state.py round`, which re-runs the trial on dev, runs `tally.py decide`, adopts the trial into `kept/` on `keep`, and restores `trial/` from `kept/` on `revert` or `stop`. Leave the loop on `stop`, because the trial that triggered it was never judged `keep`. Every `loop_state.py` command after `init` takes `--state` and the run options of `run_arms.py` (`--fixtures`, `--executor-cmd`, `--model`), and `--runs` must be the same in all of them; a run that failed twice makes the command exit 2 without a ledger entry, so re-run it.
5. When the loop ends, run `scripts/loop_state.py finish`: it runs the **holdout** split once for the original and the kept skill, decides with `tally.py decide --phase holdout`, and copies `kept/` into the target only on `keep`. On any other decision the target stays unchanged; say so. When no round has a `keep` decision in the state directory's `ledger.jsonl` (a line with `"decision": "keep"`) (every round was `revert` or `stop`), `kept/` equals the original: skip `finish`, report the holdout as `not run`, and keep the unused holdout for a later change (a decided holdout is used up).
6. Write the report. Show the final diff of the target skill and let the user review it.

### Error Handling

| Condition                               | Severity    | Action                                                                         |
| --------------------------------------- | ----------- | ------------------------------------------------------------------------------ |
| Target skill missing                    | Fatal       | Stop; name the missing path                                                    |
| `tally.py` exits 2                      | Fatal       | Stop; show stderr; fix the input, do not edit the scorer                       |
| `tally.py` exits 3                      | Fatal       | Stop; report the integrity violation; never re-run to get another verdict      |
| An executor returns no findings file    | Recoverable | Re-run that run once; if it fails again, score without it and report the count |
| Fewer runs than requested are available | Recoverable | Score what exists, state the run count, and mark the verdict as low confidence |

### Examples

- Prompt: `Measure the review skill <skill dir> against the fixtures in <fixtures dir>`
- Result: survey report with per-defect hits and negative-fixture findings for each arm.
- Prompt: `Prune the skill <skill dir> and keep only rules that change the result`
- Result: apply report with the round ledger, the holdout decision, and the diff for review.
