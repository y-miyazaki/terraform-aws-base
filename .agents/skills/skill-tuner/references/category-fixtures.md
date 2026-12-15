# Fixtures

## Layout

```text
<fixtures dir>/
  fixtures.json
  dev/<id>/<file>.txt
  holdout/<id>/<file>.txt
```

Sources carry a `.txt` suffix so language tooling ignores them; strip it in the work copy. Fixture ids are neutral (`g1`, `g2`), never descriptive.

## fixtures.json

```json
{
  "fixtures": [
    {
      "id": "g1",
      "split": "dev",
      "kind": "seeded",
      "file": "dev/g1/server.go.txt",
      "defects": [{ "id": "H1", "lines": [[35, 41]] }]
    },
    { "id": "g2", "split": "dev", "kind": "negative", "file": "dev/g2/config.go.txt", "defects": [] }
  ]
}
```

| Field     | Rule                                                                                                                                                                                                                                                                                             |
| --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `id`      | unique string                                                                                                                                                                                                                                                                                    |
| `split`   | `dev` or `holdout`                                                                                                                                                                                                                                                                               |
| `kind`    | `seeded` (has defects) or `negative` (must produce no finding)                                                                                                                                                                                                                                   |
| `defects` | `id` unique across the file (`score` checks only the split it scores), so write it as `<fixture id>-D<n>` (for example `g1-D1`): a bare `D1` repeated in two fixtures of one split makes `score` fail with `duplicate defect id`; `lines` is a non-empty list of inclusive `[start, end]` ranges |
| `length`  | optional positive integer, the file's line count; a finding with a larger line number is reported as `unanchored`                                                                                                                                                                                |

The scorer rejects duplicate ids, a negative fixture that lists defects, and a range whose start is after its end.

## Authoring rules

- Take sources from real code with a defect inserted, or from a real past defect. A mutation that existing tests detect proves the defect is real; a design-level defect needs a written failure scenario instead.
- Put each defect's range around the line a reviewer would cite, plus a few lines of margin on both sides; a defect caused by a missing statement gets the lines around the gap.
- Remove any comment, name, or marker that reveals the defect.
- Make negative fixtures look suspicious but be correct: a documented error ignore, a documented once-initialisation, a clean concurrent worker pool. They measure false positives.
- Keep the holdout split disjoint from the dev split and out of the proposer's sight.

## Size

| Split   | Seeded fixtures | Negative fixtures |
| ------- | --------------- | ----------------- |
| dev     | at least 5      | at least 2        |
| holdout | at least 4      | at least 2        |

Cover every defect class the skill claims to find in at least one fixture; a rule with no fixture cannot be judged and must not be deleted on this evidence.

## Generating fixtures

- Delegate authoring to a subagent on a different model than the executors; never author from the target skill's rules, and do not let the author read the target skill.
- Brief the author for defects a careful reviewer might miss, with a written failure scenario for each (concrete input, wrong result), kept outside the fixture directories.
- Require each file to compile or parse standalone, with neutral names and no comment that reveals the defect; add `length` and line ranges, then check the ranges with `cat -n`.
- Add the new fixtures to `fixtures.json` and reuse the set on later runs; add fixtures instead of replacing them so earlier measurements stay comparable. A holdout that has been decided is used up: change the `split` of its fixtures to `dev` (the `split` field decides, not the directory; leave the files where they are), add fresh `holdout` fixtures, and start a new ledger.

## Bias to disclose

Fixtures written by the same model family that runs the executors favour defects that family already finds. State this in the report and prefer defects from real history when they exist.
