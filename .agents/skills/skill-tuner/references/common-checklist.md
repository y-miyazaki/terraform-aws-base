# Checklist

## Before measuring

- Fixtures validate: `tally.py score` runs on a sample findings file without exit 2.
- The work directory is outside the target skill and outside the fixture sources.
- Every arm uses the same executor model, prompt wording, and number of runs.
- The prompt contains no defect description, fixture kind, or split name.

## Each round

- The proposal changes exactly one thing and cites run evidence.
- The proposer has read dev data only.
- `tally.py decide` produced the verdict; its exit status was 0.
- A `revert` restored every touched file from the snapshot.

## Before reporting

- The holdout ran once, after the loop ended.
- The report states the run count per arm, the executor model, and the fixture bias from [category-fixtures.md](category-fixtures.md).
- The final diff is shown for review; nothing was committed, pushed, or merged.
