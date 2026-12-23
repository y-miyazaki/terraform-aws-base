# Checklist

## Before measuring

- Fixtures validate: `tally.py score --split dev` (and `--split holdout`) runs on a sample findings file without exit 2.
- The work directory is outside the target skill and outside the fixture sources.
- Every arm uses the same executor model, prompt wording, and number of runs.
- The prompt contains no defect description, fixture kind, or split name.
- The plan table (executor model, judge model, arms, split, runs, judge repeats, rounds limit, launches per command with the total and the budget, and the items and guards per split once the fixtures exist) was shown after the fixtures existed and confirmed before the first measurement; a non-interactive run printed it to its log and took the models from explicit inputs.

## Each round

- The proposal changes exactly one thing and cites run evidence.
- The proposer has read dev data only.
- `tally.py decide` produced the verdict; its exit status was 0. Its confidence label is reported with it.
- The launch count of each measuring command was shown before it ran, and a count above `MAX_LAUNCHES` ran only with the user's consent.
- A `revert` restored every touched file from the snapshot.

## Before reporting

- The holdout ran at most once, after the loop ended, or is reported `not run` when no round was kept.
- The report states the run count per arm, every model used (executor, fixture author, proposer, reviewer), the model classes not measured, the share of `real` fixtures, and the fixture bias from [category-fixtures.md](category-fixtures.md).
- The final diff is shown for review; nothing was committed, pushed, or merged.
