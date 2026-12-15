# Output Format

## Overview

- Target: `<skill path>`
- Mode: `survey` or `apply`
- Executor: `<model or CLI>`; runs per arm: `<N>`
- Models: one line naming every model other than the executor that produced fixtures, proposals, or reviews (fixture author, proposer, reviewer); write `unknown` for a model the harness did not expose
- Status: `measured` | `improved` | `no-change` | `failed`

## Metrics

One row per arm and split.

| Arm     | Split | Runs | Recall | Negative findings | Off-target findings | Unanchored |
| ------- | ----- | ---- | ------ | ----------------- | ------------------- | ---------- |
| bare    | dev   | 5    | 0.00   | 0                 | 0                   | 0          |
| current | dev   | 5    | 0.00   | 0                 | 0                   | 0          |

Follow with one line per defect that any arm missed in more than half of its runs: `<defect id>: <arm> hit <n>/<runs>`.

## Rounds

Apply mode only. One row per round, in order.

| Round | Change (one line) | Evidence run | Decision | Reason |
| ----- | ----------------- | ------------ | -------- | ------ |

## Holdout

Apply mode only: the `decide --phase holdout` result for the original and the final skill, or `not run` with the reason.

## Findings

Numbered list of what the measurement showed: rules that changed no result, a rule that produced false positives in a negative fixture, a defect no arm found.

## Limits

State the fixture bias, the run count, and any run that was scored without a findings file.

## Diff

Apply mode only: the final diff of the target skill for the user to review.

## Rules

- Report numbers copied from `tally.py` output; do not recompute them.
- A `keep` on a small gain is reported as low confidence.
- Do not claim the skill is better than before unless the holdout decision confirms it.
