# Fixtures

## Layout

```text
<fixtures dir>/
  fixtures.json
  dev/<id>/<file>.txt
  holdout/<id>/<file>.txt
```

Sources carry a `.txt` suffix so language tooling ignores them; strip it in the work copy. Task `inputs` follow the same rule: a file `name.ext.txt` is copied as `name.ext` (a plain `notes.txt` stays). A task input whose name has no extension of its own (`Makefile`, `Dockerfile`, `.nvmrc`) keeps its `.txt`, so store such inputs without the suffix. Fixture ids are neutral, never descriptive, and number from 1 inside each split with the split as prefix: `d1`, `d2` in dev, `h1`, `h2` in holdout; assertion, rubric, defect and guard ids append to the fixture id (`d1-A1`, `d1-R1`, `d1-D1`, `d1-G1`), so ids stay unique across the file.

Vocabulary: a **fixture** is one input unit (one source file, or one task with its inputs); an **item** is one check inside it (a seeded defect, a task assertion, a rubric item); a **guard** is one must-not check (a guard region, a guard assertion, or a negative fixture without guard entries); a **run** repeats every fixture once per arm (`--runs`); a **launch** is one model call (executor or judge).

## fixtures.json

```json
{
  "fixtures": [
    {
      "id": "d1",
      "split": "dev",
      "kind": "seeded",
      "file": "dev/d1/server.go.txt",
      "length": 120,
      "defects": [{ "id": "d1-D1", "lines": [[35, 41]] }],
      "guards": [{ "id": "d1-G1", "lines": [[60, 66]] }]
    },
    {
      "id": "d2",
      "split": "dev",
      "kind": "negative",
      "file": "dev/d2/config.go.txt",
      "length": 200,
      "guards": [
        { "id": "d2-G1", "lines": [[10, 18]] },
        { "id": "d2-G2", "lines": [[40, 52]] }
      ]
    }
  ]
}
```

| Field     | Rule                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| --------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `id`      | unique string                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `split`   | `dev` or `holdout`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `kind`    | `seeded` (has defects) or `negative` (must produce no finding)                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `defects` | `id` unique across the file (`score` checks only the split it scores), so write it as `<fixture id>-D<n>` (for example `d1-D1`): a bare `D1` repeated in two fixtures of one split makes `score` fail with `duplicate defect id`; `lines` is a non-empty list of inclusive `[start, end]` ranges                                                                                                                                                                                                                                   |
| `guards`  | optional list on a `seeded` or `negative` fixture: each entry `{"id": "<fixture id>-G<n>", "lines": [[start, end], ...]}` is one correct near-miss region that must draw no finding, and counts as one guard. A finding inside a guard's lines of a `seeded` fixture, or anywhere in a `negative` fixture, is a negative finding. A `negative` fixture without `guards` counts as one guard. Ids are unique across defects and guards; ranges lie within 1..`length` (when given) and must not overlap the fixture's defect ranges |
| `length`  | optional positive integer, the file's line count; a finding with a larger line number is reported as `unanchored`                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `source`  | optional provenance: `real` (a defect or request that happened), `user` (a case the user described) or `synthetic` (written for the fixture set); the scorer ignores it, the report states the share of `real` fixtures                                                                                                                                                                                                                                                                                                            |

The scorer rejects duplicate ids, a negative fixture that lists defects, a range whose start is after its end, and a guard range outside 1..`length` or overlapping a defect range.

## Task fixtures

A `task` fixture gives the executor a prompt and a directory of inputs and scores what the run leaves behind. Use it for any skill whose output is not a list of defects at line numbers: a skill that writes files, answers a question, or produces a report.

```json
{
  "id": "d1",
  "split": "dev",
  "kind": "task",
  "prompt": "List the untested functions of this module and add tests for them.",
  "inputs": "dev/d1/repo",
  "assertions": [
    { "id": "d1-A1", "type": "file_exists", "path": "tests/test_parse.py" },
    { "id": "d1-A2", "type": "output_matches", "pattern": "parse_args" },
    { "id": "d1-G1", "type": "output_absent", "pattern": "format_name", "guard": true }
  ],
  "rubric": [{ "id": "d1-R1", "text": "The report names the scanned scope before the findings." }]
}
```

`inputs` is a directory (relative to `fixtures.json`) copied fresh for every run; the executor works only inside that copy. The prompt must not name an assertion, a rubric item, or the arm.

| Assertion type                    | Fields            | Holds when                                                                                        |
| --------------------------------- | ----------------- | ------------------------------------------------------------------------------------------------- |
| `file_exists`, `file_absent`      | `path`            | the path exists or is missing in the run's work copy                                              |
| `file_contains`                   | `path`, `pattern` | a line of the file matches the regular expression                                                 |
| `output_matches`, `output_absent` | `pattern`         | the executor's final answer does or does not match the regular expression                         |
| `transcript_matches`              | `pattern`         | the transcript (tool calls and replies) matches, for example a reference file the skill must read |
| `command_exits`                   | `argv`, `code`    | the command (no shell, run in the work copy, 60 s limit) exits with `code` (default 0)            |

- Paths are relative and must not contain `..`; ids are unique across the whole file (write `<fixture id>-A<n>`).
- `guard: true` marks a false-positive guard: a failed guard adds one negative finding per run instead of lowering a hit. Write a guard for something a correct run must not do (naming a well-tested function as a gap, editing a protected file).
- A fixture needs at least one assertion or rubric item. A split with only rubric items has no deterministic recall; its verdicts then rest on the judge alone, so say so in the report.

### Rubric items

A rubric item is one binary criterion that a separate judge model grades from the task, the final answer, the end of the transcript and the list of files left: write it so a stranger can decide it from that evidence (use it for report quality and for procedure that the transcript does not show). The judge never sees the arm name. Prefer several narrow items over one "is the report good" item, because the scorer counts items, not impressions.

One judge call per run grades the rubric items of every task fixture of the split together, `--judge-repeats` times (default `DEFAULT_JUDGE_REPEATS`, once), and the majority counts. One verdict cannot disagree with itself, so with one repeat instability is not measured (`rubric_agreement` is null) and every item counts. To detect unstable items, ask for `--judge-repeats 3`: an item on which fewer than 70% of the observations were unanimous is then reported as unstable and left out of the decision. Each extra repeat costs one launch per arm and run (3 repeats: 2 extra). Approve the rubric with the fixtures; the proposer sees the dev rubric only, never the holdout rubric.

## What a fixture can measure

| Skill output                                      | Fixture kind                            |
| ------------------------------------------------- | --------------------------------------- |
| Defects found at code locations                   | `seeded` and `negative`                 |
| Files created or changed, commands that must pass | `task` with file and command assertions |
| Facts, names or lists in an answer                | `task` with output assertions           |
| Which reference or script the skill used          | `task` with `transcript_matches`        |
| Report quality, reasoning, order of steps         | `task` with rubric items (model-judged) |

Not measurable here: many-turn conversations, outcomes that need a person, and quality that no rubric item can state. Report such a skill as partly measured.

## Authoring rules

- Take sources from real code with a defect inserted, or from a real past defect. A mutation that existing tests detect proves the defect is real; a design-level defect needs a written failure scenario instead.
- Put each defect's range around the line a reviewer would cite, plus a few lines of margin on both sides; a defect caused by a missing statement gets the lines around the gap.
- Remove any comment, name, or marker that reveals the defect.
- Make negative fixtures look suspicious but be correct: a documented error ignore, a documented once-initialisation, a clean concurrent worker pool. They measure false positives. Prefer near misses: for each defect class the skill claims, code that resembles that defect but is correct, so a change that over-reports the class shows up.
- Vary the fixtures along the axes the skill's inputs vary: file size, each language or format the skill claims, defect depth (one line versus across functions or files), and for task prompts the wording (formal, casual, a request that does not name the skill). A set that varies along one axis only measures that axis.
- Keep the holdout split disjoint from the dev split and out of the proposer's sight.

## Size

`MIN_ITEMS` at the top of `scripts/tally.py` holds the fewest items and guards per split (dev and holdout), and `MAX_FIXTURES` the most fixtures per split (3; all kinds count). `tally.py decide` and `verdict`, `scripts/run_arms.py`, and `scripts/loop_state.py` before it runs anything, refuse a split below the minimums or above `--max-fixtures` (default `MAX_FIXTURES`; raise it only with the user's consent). Items and guards inside a fixture are not limited; only the minimums apply. Items are the recall items (seeded defects, task assertions that are not guards, rubric items); guards are guard regions, guard assertions, and negative fixtures without guard entries. Use 3 fixtures per split that each pack many items and guards, and merge thin fixtures into denser ones: every task fixture costs one launch per arm and run (see "Cost" in [category-measurement.md](category-measurement.md)), while its items are nearly free. Cover every defect class the skill claims to find in at least one item; a rule with no item cannot be judged and must not be deleted on this evidence.

Aim higher when the fixtures are reused for tuning:

- More than the minimum items when the skill's items are hit 90-100% of the time: near that ceiling a one-run decision keeps an unchanged skill often (see the table under "Decision rule" in [category-measurement.md](category-measurement.md)), and 30 items do clearly better than 20.
- At least one guard per two items, with near misses for each claimed class; a set of mostly positive items rewards a skill that reports everything.
- A holdout with as many items as the dev split once items are plentiful: the holdout decides once, so its size sets how much a final `keep` can be trusted.

## Generating fixtures

- Delegate authoring to a subagent on a different model than the executors; never author from the target skill's rules, and do not let the author read the target skill.
- Brief the author for defects a careful reviewer might miss, with a written failure scenario for each (concrete input, wrong result), kept outside the fixture directories.
- Require each file to compile or parse standalone, with neutral names and no comment that reveals the defect; add `length` and line ranges, then check the ranges with `cat -n`.
- Write 3 dense fixtures per split: put several defects in one file, and pack the near misses as `guards` regions into one negative file (or beside the defects of a seeded file) instead of one negative file per near miss.
- Add the new fixtures to `fixtures.json` and reuse the set on later runs; add fixtures instead of replacing them so earlier measurements stay comparable. A holdout that has been decided is used up: change the `split` of its fixtures to `dev` (the `split` field decides, not the directory; leave the files where they are), add fresh `holdout` fixtures, and start a new ledger.

## Bias to disclose

Fixtures written by the same model family that runs the executors favour defects that family already finds. State this in the report and prefer defects from real history when they exist.
