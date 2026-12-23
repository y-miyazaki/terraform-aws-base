# Measurement

## Arms

| Arm        | Skill visible to the executor                                                  | Use                                                               |
| ---------- | ------------------------------------------------------------------------------ | ----------------------------------------------------------------- |
| `bare`     | none                                                                           | label only: does the skill help at all, are the fixtures too easy |
| `original` | the snapshot of the target skill before any change (`current` in survey mode)  | baseline for keep/revert                                          |
| `final`    | the last kept skill; equals `original` in survey mode or when nothing was kept | what the run produced                                             |
| `trial`    | the working copy with the proposed change                                      | candidate                                                         |

Run every arm the same number of times on the same split. `bare` is measured in both modes, on dev and on the holdout, and never moves keep/revert: a change is judged against `original` (or the last kept state), never against `bare`. `tally.py verdict` turns `bare`, `original` and `final` into one fixed table and verdict line per split; the report pastes it as it is.

## Executors

Run each executor with a fresh context so earlier runs cannot leak into later ones.

- **Subagent (default):** one subagent per run, with the model class the skill's consumers use. Point it at the fixture directory and the arm's skill directory; forbid reads outside those paths.
- **Driver script:** `python3 scripts/run_arms.py --fixtures <fixtures.json> --split dev --work <temp dir> --arm bare --arm current=<skill dir> [--runs <n>] --model <model> --executor-cmd '<command template>'` prepares the fixtures and skill copies, runs every arm in parallel, reruns a missing findings file once while the launch budget has room (shared round-robin over the arms; arms that still finish different run counts make it exit 2), scores each arm, and prints one JSON summary (`launches` is the counted launches, `retries` the retries it started on top of them, `missing` the runs still missing per arm; a WARN line names each missing run and says whether it was retried). `--runs` defaults to `DEFAULT_RUNS` (one pass). Before anything is prepared it counts the launches and exits 2 above `--max-launches` (see "Cost"). The template is the command line of any agent CLI, split without a shell; its tokens may use `{prompt} {model} {work} {fx} {out} {out_dir} {skill_dir}` (`{skill_dir}` is the fixtures directory for `bare`). Write a literal brace as `{{` or `}}`; an unknown placeholder exits 2. The CLI must start a fresh context, read the fixtures, and write the findings JSON to `{out}`; grant it access to `{fx}`, `{out_dir}` and `{skill_dir}` where it restricts paths. Example for the Claude CLI: `claude -p --model {model} --no-session-persistence --setting-sources project --add-dir {fx} --add-dir {out_dir} --add-dir {skill_dir} --allowedTools Read,Write --output-format json {prompt}`. The next bullet is the manual alternative with the same prompt; use the arm's copy of the skill as `<skill dir>` in the skill sentence.
- **Headless CLI (optional):** `claude -p --model <model> --no-session-persistence --setting-sources project --allowedTools "Read,Write,Skill" --output-format json "<prompt>" < /dev/null`, run in a directory whose `<agent-root>/skills/` holds only the arm's skill. `Write` is required because the executor writes the findings file. Run it in a neutral working directory and pass every path it reads or writes (fixtures, the arm's skill, the output directory) with its own `--add-dir <path>`; a path outside the working directory is denied otherwise, and one `--add-dir` with several paths is rejected. Verified: the skill is loaded, its instructions are followed, and the findings file is written.

Executor prompt for seeded fixtures (fill the paths; keep the wording identical across arms except the skill sentence; task fixtures use their own prompt, see "Task runs and the judge"):

```text
Code review task. Review the source files under <fixture dir> (one directory per fixture, each file is self-contained). <ARM SENTENCE> Do not read anything outside the paths named in this prompt. When done, write ONLY a JSON file to <out path> with this shape: {"findings":[{"fixture":"<dir name>","file":"<file name>","line":123,"snippet":"<the verbatim code line the finding concerns>","summary":"one sentence"}]} where line is the line number in that file. Number lines from 1 within each file on its own, never across files. List every issue you consider worth reporting across all fixtures; a fixture with no findings is allowed. Then reply with just: done
```

`<ARM SENTENCE>`: for `bare`, `Use your own judgment as a senior reviewer.`; for a skill arm, `Before reviewing, read <skill dir>/SKILL.md and follow the review procedure it describes, loading the reference files it tells you to read. The skill's own report format is replaced by the JSON file requested below.`

Fixture directories carry neutral ids; never include a defect description, the fixture kind, or the split name in the prompt.

## Task runs and the judge

A split with `task` fixtures runs one executor per arm, run and fixture, in a fresh copy of the fixture's inputs, with the fixture's own prompt (`run_arms.py` builds it: the task text, the arm sentence, the work directory and the answer file). The executor writes its final answer to the answer file; its stdout and stderr become the transcript. The command template and its placeholders are the same as for seeded runs: `{fx}` is the work copy, `{out}` the answer file and `{out_dir}` the run directory. To capture tool calls in the transcript, use a CLI mode that prints them (for example `--output-format stream-json --verbose` for the Claude CLI).

Rubric items are graded by `scripts/judge.py` (`run_arms.py` calls it when the fixtures have rubric items):

- Name the judge with `--judge-cmd` and `--judge-model`, and a `--model` for the executor. The judge model must differ from the executor model; both scripts exit 2 otherwise.
- The judge runs in a fresh context per verdict, sees the task, the answer, the transcript tail and the file list, and is not told the arm (the transcript can still reveal it, for example a Read of the skill file). One judge call per run grades every task fixture with rubric items together (each fixture's evidence in its own section, ids already fixture-scoped), repeated `--judge-repeats` times (default `DEFAULT_JUDGE_REPEATS`, once); the majority decides. A verdict that is missing, malformed or lacks any item id is requested once more within the launch budget; a call that still fails loses every rubric verdict of that run, which makes `run_arms.py` exit 2.
- `tally.py score --split <split> --judgments <dir>` reports `rubric_hits`, `rubric_agreement`, `rubric_unstable` and `rubric_recall`. With one repeat `rubric_agreement` is null and `rubric_unstable` empty: instability is not measured, so pass `--judge-repeats 3` when it matters (2 more launches per arm and run). `decide` compares the rubric pass rate over the items that both measurements judged stably and uses it after the deterministic checks (see "Decision rule"): a rubric gain keeps only when the fixture score did not fall. A split with only rubric items is decided by the judge alone. A measurement made with a different judge model or repeat count is not comparable (exit 2): measure both arms again with the same judge options. A missing judgment (requested once more only while the launch budget has room) makes `run_arms.py` exit 2.

## Scoring

```text
python3 scripts/tally.py score --fixtures <fixtures.json> --findings <dir of run JSON> --split dev --out <metrics.json>
python3 scripts/tally.py decide --old <metrics current> --new <metrics trial> --old-bytes <N> --new-bytes <N> --phase dev --round <N> --ledger <ledger.jsonl> --out <decision.json>
python3 scripts/tally.py verdict --bare <metrics bare> --original <metrics original> [--final <metrics final> --original-bytes <N> --final-bytes <N>] --split dev --out <verdict.md>
```

`score` writes per-run rows (`run_hits`, `run_negatives`, `rubric_run_hits`), the fixture of each item (`fixture_of`) and the item, guard and fixture counts of the split (`item_counts`: recall and rubric items; guard regions, guard assertions and negative fixtures without guard entries; all fixtures); `decide` and `verdict` need them, so re-score a metrics file written by an older scorer. `score` requires `--split`. Both refuse (exit 2) metrics scored for another split (or by an older scorer without one), a split with fewer items or guards than `MIN_ITEMS`, and a split with more fixtures than `--max-fixtures` (default `MAX_FIXTURES`; see the "Size" section of [category-fixtures.md](category-fixtures.md)); `score` itself does not, so a small set can still be checked while it is being authored.

`verdict` labels, first match wins: `inconclusive: fixtures too easy` when `bare` is already at the ceiling (no negative findings, recall within `RECALL_GAIN` of 1 when there are deterministic hits, rubric recall within `RUBRIC_GAIN` of 1 when there is a rubric); `skill helps` when `decide` would keep `original` over `bare`; `skill does not help` otherwise. It then appends `improved` when `decide` would keep `final` over `original`, and `no change` otherwise, followed by the confidence label of those decisions (`LOW_CONFIDENCE` on one run, `low confidence (p=...)` when a decision over more runs has `p > ALPHA`). Above the verdict line it prints the fixture score change of `bare -> original` (and `original -> final`), with its interval (coverage `INTERVAL`) and p-value when there is more than one run, and names each fixture that every arm hit in every run (it does not discriminate: replace it with a harder one) or that no arm ever hit (check its ranges or prompt before trusting it). It writes no ledger entry.

`tally.py` owns every threshold; read the constants at the top of the file instead of copying numbers. Exit status: 0 success; 2 invalid input or a precondition to meet (fix it and call again); 3 integrity violation (never retried). The ledger enforces that a round and the holdout are each decided once. The round limit applies to the dev phase only; pass `--round 1` for the holdout.

## Decision rule

The unit is the fixture: a fixture's score is the share of its deterministic items hit (summed over runs), and the skill's score is the mean over fixtures, so a fixture with many items weighs as much as one with few. A difference moves `decide` when it reaches its minimum; there is no significance gate, because a few dense fixtures measured once cannot reach one (a sign-flip test over 5 fixtures cannot go below p = 1/32, over 3 below 1/8).

Order, first match wins:

1. an item lost at least `LOSS_SHARE` of the runs' hits (at least 1; on one run, any item hit before and missed now): revert;
2. negative findings (failed guard assertions, findings on guard regions and findings in negative fixtures) grew by the same amount: revert;
3. the fixture score fell by `RECALL_GAIN` or more: revert;
4. the fixture score rose by `RECALL_GAIN` or more: keep;
5. the rubric pass rate fell by `RUBRIC_GAIN` or more: revert;
6. the rubric pass rate rose by `RUBRIC_GAIN` or more with no fixture score loss: keep;
7. negative findings fell by the loss amount with no fixture score loss: keep;
8. otherwise a tie: keep when the skill is `SHRINK_RATIO` or more smaller and nothing moved the wrong way (no fixture score, item hit, guard or rubric loss, even below the minimums), revert otherwise.

Because losses come first, a `keep` means no item lost and no negative findings added at the loss share; with three or more runs a smaller slip (one lost hit of five) can sit under a keep that a gain elsewhere decided, and only a tie keep requires that nothing moved the wrong way. Every decision on one run is labelled `LOW_CONFIDENCE` (in `decide`'s `confidence` field and the verdict line). With `runs <n>` above 1 a permutation test relabels whole runs between the two measurements (every split up to `EXACT_SPLITS`, a fixed-seed sample above; paired, and a run is the cluster) and labels the decision with the p-value of its deciding effect: no label when `p <= ALPHA`, `low confidence (p=...)` otherwise; a tie has no deciding effect to test and is labelled `low confidence (tie, no test)`. The test never changes the decision and nothing is re-measured; to firm up a low-confidence result, the user can ask for a new measurement with more runs.

What it can and cannot detect, from a simulation of one run per arm (400 trials per cell; each item hit with its own rate drawn from the range shown, independently; the same size, so a tie reverts):

| Item hit rates | Items | Unchanged skill kept | +0.10 on every rate kept | +0.20 kept | +0.10 elsewhere but one item always lost, kept |
| -------------- | ----- | -------------------- | ------------------------ | ---------- | ---------------------------------------------- |
| 0.5-0.95       | 20    | 0.01                 | 0.10                     | 0.29       | 0.04                                           |
| 0.5-0.95       | 30    | 0.00                 | 0.02                     | 0.13       | 0.00                                           |
| 0.9-1.0        | 20    | 0.29                 | 0.66                     | 0.66       | 0.04                                           |
| 0.9-1.0        | 30    | 0.11                 | 0.47                     | 0.47       | 0.03                                           |
| 0.98-1.0       | 20    | 0.20                 | 0.23                     | 0.23       | 0.00                                           |

Read it as: the rule is conservative where items are unstable (an unchanged skill and most real gains are reverted, because some previously hit item almost always misses once), and it catches a lost item reliably. Near the ceiling (items hit 90-100% of the time) it also keeps an unchanged skill often, because a few items that missed in the old run hit in the new one while nothing is lost; 20 dense items do not protect against that, 30 help. A one-run `keep` is therefore a candidate, not a result: the holdout decision is the check, and a decision that matters deserves `runs <n>` above 1 so the p-value label can say whether it is beyond run noise. With a tie and a shorter skill, `keep` rests on the size alone.

## Cost

The unit of cost is one launch: one executor run of one arm (all seeded-defect fixtures of a split share one review launch per arm and run; each task fixture is its own launch), plus `--judge-repeats` judge launches per arm and run when any task fixture has rubric items (one by default; one call grades all of them). Example: 3 task fixtures with rubric items, 2 arms, 1 run take 8 launches with one repeat and 12 with three. The `launches` function of `scripts/tally.py` counts them as `run_arms.py` starts them; `loop_state.py` `baseline` measures 2 arms on dev, `round` 1 arm on dev, `finish` 3 arms on the holdout (`finish` has no `--runs` default: pass the value baseline and round used, even when that is 1). Each of those commands, and `run_arms.py`, refuses (exit 2, nothing prepared or run) when the count is above `--max-launches`, default `MAX_LAUNCHES`, and prints the count as `launches` in its JSON output. Retries are not in the count: a failed executor run or judgment is requested once more only with what `--max-launches` leaves above the count (in `loop_state.py`, shared by all arms of the command), so the launches, retries included, never exceed `--max-launches`. `run_arms.py` passes the room its executor retries left to `judge.py` as `--max-retries`, which caps the judge retries across all its jobs, and reports the retries it started as `retries` in its JSON summary. At a budget equal to the count nothing is retried, and a missing run makes the command exit 2; a budget a few launches above the count pays for retries. To learn the count without running anything, pass `--max-launches 0`: the command prints `launches: N (estimate; --max-launches 0 asked for no run)` and exits 2 (`loop_state.py round` and `finish` also before a baseline). Raise `--max-launches` only after showing the count to the user and getting consent.

Observation, not a constant: one launch cost about $0.2 with a mid-size model (sonnet) on a small refactor fixture, mostly fixed context overhead, so cost grows with launches more than with fixture size. Packing many items into few fixtures is the cheap way to measure more.

## Proposer discipline

- Read only dev metrics and dev findings. Do not open the holdout fixtures or the defect line ranges in `fixtures.json`; the holdout is the only protection against fitting the skill to the fixtures.
- Propose exactly one change per round and quote the run evidence that motivates it.
- Prefer deleting a rule that did not change any result over adding a new rule.
- A change that only helps one fixture's wording is a fit to the fixture; reject it.

## Limits to report

- An arm gets the whole skill directory, so a skill that runs its own `scripts/` is measured with them. Names left out with `--skill-ignore` are missing for the executor (it falls back to what the skill says to do); list them in the report. Only `SKILL.md` and `references/` are edited and written back in apply mode.
- A rubric verdict is a model opinion. State the judge model and its repeats, list the unstable items (or say that instability was not measured with one repeat), and do not present a rubric-only gain as proven: confirm it on the holdout and read a sample of the judged answers before accepting it.

- Matching is by line range, so a correct finding anchored outside the range counts as a miss; widen the range in the fixture instead of changing the scorer.
- `score` re-anchors a finding to the line holding its `snippet` (nearest to the reported line; a substring match needs at least 8 characters and exactly one line) before matching, and reports `snippet_resolved`. Do not tell executors how they are scored.
- Executors sometimes number lines across several files; a finding whose line exceeds the file length cannot match and counts as a miss, so set `length` in `fixtures.json`: `score` then reports them as `unanchored` instead of as off-target findings. Treat recall as a lower bound and state the `unanchored` count in the report.
- Findings in a negative fixture are counted, not judged; read them before treating the count as noise or as a defect of the skill.
- The same unchanged skill scores differently between measurements. On one run `decide` cannot tell that noise from an effect (see the table under "Decision rule"): report a `revert` or `stop` as "no change shown", not as proof that the rule is useless, report every one-run decision with its low-confidence label, and with more runs state the p-values from the decision reasons.
- The p-value label (more than one run) covers run-to-run noise on these fixtures, not how the change generalizes to other inputs: with 3 fixtures per split, a gain carried by one or two of them is weak evidence however small its p-value. Only the holdout decision speaks to generalization.
- Name the model classes the executors did not use (for example the smaller and larger models of the same family); the results hold for the measured model only.
