# Output Format

## Conclusion

Three to five plain sentences, read first and understandable without the tables: what was measured (target skill, mode, fixture count, runs per arm, executor model, and the judge model with its repeats or no judge), whether the skill did better than the bare model, whether a change was kept and whether the target skill changed (only a holdout `improved` changes it), and the confidence label in plain words (for example "one run each, so this is a low-confidence result"). Name no metric values here; they are in Metrics. Its last sentence says whether there are proposals (see Proposals). End with one status line: `Status: measured | improved | no-change | failed`.

Name the models that produced fixtures, proposals or reviews (fixture author, proposer, reviewer) in one short line under the conclusion; write `unknown` for a model the harness did not expose.

## Proposals

Changes to the target skill that the measurement suggests, derived only from the pasted verdict output (no new numbers). One bullet each, stating the evidence (item ids and the runs that hit them, as `tally.py` printed them), the proposed change (the rule or section of the target skill and a concrete direction for its wording), and `hypothesis, not yet measured` unless a round measured that change (then name the round and its decision). Sources:

- an item that every arm, or the skill arm, missed: a rule to add or sharpen;
- an item the skill arm hit in fewer runs than `bare`: a rule that may mislead;
- a rule whose items `bare` hit as often as the skill arm, so the rule changed no result: a deletion candidate.

Write `none` with the reason when there is nothing to propose.

## Metrics

One `### dev` and, when the holdout ran, one `### holdout` subsection. Paste the `tally.py verdict` output for that split as it is: the `bare` / `original` / `final` table, the lines for items an arm hit in fewer than half of its runs, the lines for fixtures that no arm separates, the change line per compared pair (`fixture score ...`, with its interval and p-value when there was more than one run, `one run: no interval` otherwise), and the verdict line. Do not add arms, rows or columns. Right below the pasted output, keep the column bullets that `tally.py verdict` prints under the table, one per column (fixture score, recall, negative findings, off-target findings, unanchored, and rubric recall when the table has it); do not merge them into a sentence. For task fixtures, the recall counts assertion hits and negative findings count failed guard assertions; `n/a` marks a column the fixtures do not produce.

The verdict line reads `**Verdict (<split>):** <value> (<plain words>); <change> (<plain words>)[; <confidence>]`, each label followed by what it means in plain words: `<value>` is `skill helps`, `skill does not help` or `inconclusive: fixtures too easy` (the skill's worth cannot be measured with these fixtures; add harder ones); `<change>` is `improved` or `no change`; `<confidence>` is each confidence label of the two decisions behind it (see "Decision rule" in category-measurement.md), absent when both passed the test. Only the holdout `improved` means the skill got better.

When the fixtures have rubric items, list each id in `rubric_unstable` with its `rubric_agreement` below the table; with one judge repeat (`rubric_agreement` null) write `rubric stability not measured (one judge repeat)` there instead.

## Rounds

Apply mode only. One row per round, in order. The Decision is the one `decide` recorded; Confidence is its `confidence` field (`none` when it is empty), Effect is the trial's own effect against the kept skill, copied from the round line that `loop_state.py report` prints (from the `effect` field of the round's decision file): the fixture score delta and the items gained and lost (`none` when none); the bare / original / final table cannot show it, because after a revert the final skill equals the original. Reason quotes the decision reason (with its p-value when there was more than one run; a tie names the delta and the thresholds it missed), and Launches is the round's `launches` (the counted launches; retries come on top, only within `--max-launches`, see "Cost" in category-measurement.md).

| Round | Change (one line) | Evidence run | Decision | Confidence | Effect | Reason | Launches |
| ----- | ----------------- | ------------ | -------- | ---------- | ------ | ------ | -------- |

## Holdout

Apply mode only: one short statement of the `decide --phase holdout` result for the original and the final skill, or `not run` with the reason.

## Findings

Short prose bullets (no table) on what the measurement showed, the most important first: a rule that changed no result, a rule that produced false positives in a negative fixture, a defect no arm found.

## Limits

Short prose bullets (no table): the fixture bias; the share of fixtures whose `source` is `real` (or `unknown` when the field is absent); the run count; any run scored without a findings file or answer; the model classes the executors did not use; what the fixtures cannot measure for this skill (see "What a fixture can measure" in category-fixtures.md). Mark every verdict that rests on rubric items as judged by a model, and say so when most items were unstable.

## Diff

Apply mode only: the final diff of the target skill for the user to review.

## Rules

- Report numbers copied from `tally.py` output; do not recompute them.
- A `keep` decided on one run, with a p-value above `ALPHA`, or carried by one or two fixtures, is reported as low confidence.
- Do not claim the skill is better than before unless the holdout decision confirms it.
