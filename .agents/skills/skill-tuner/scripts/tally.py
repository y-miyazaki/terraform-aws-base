#!/usr/bin/env python3
"""Score skill runs against seeded-defect and task fixtures and decide keep or revert.

Scorer for the skill-tuner loop; the skill's references describe when each command runs.

  tally.py score  --fixtures FILE [--findings DIR] [--task-runs DIR] [--judgments DIR]
                  --split dev|holdout --out FILE
  tally.py decide --old FILE --new FILE --old-bytes N --new-bytes N
                  --phase dev|holdout --round N --ledger FILE [--max-rounds N] [--max-fixtures N] --out FILE
  tally.py verdict --bare FILE --original FILE [--final FILE] [--original-bytes N --final-bytes N]
                   --split dev|holdout [--max-fixtures N] --out FILE

Exit status: 0 success; 2 invalid input or usage, or a precondition the caller can meet (comparable measurements,
minimum items per split), so fix it and call again; 3 integrity violation, which is never retried.
"""

from __future__ import annotations

import argparse
import collections
import itertools
import json
import math
import random
import shutil
import sys
from pathlib import Path

import tasks as task_fixtures

EXIT_OK = 0
EXIT_INVALID = 2
EXIT_INTEGRITY = 3

# The decision rule (see "Decision rule" in category-measurement.md). The unit is the fixture: its score is the share
# of its deterministic items hit, and the skill's score is the mean over fixtures. An effect decides when it reaches
# its minimum; there is no significance gate, because a few dense fixtures measured once cannot reach one. With more
# than one run, a permutation test over whole runs labels the decision (one-sided p <= ALPHA) but never changes it.
ALPHA = 0.05
DEFAULT_RUNS = 1
# Minimum effects: fixture score, rubric pass rate, skill size share.
RECALL_GAIN = 0.05
RUBRIC_GAIN = 0.10
SHRINK_RATIO = 0.03
# A loss is an item that lost, or negative findings that grew by, LOSS_SHARE of the runs (at least 1): with one run,
# any previously hit item that is missed and any new negative finding.
LOSS_SHARE = 0.4
DEFAULT_MAX_ROUNDS = 8
# Up to EXACT_SPLITS relabelings every split of the pooled runs is tested; above it a fixed-seed sample of SAMPLED_SPLITS.
EXACT_SPLITS = 20000
SAMPLED_SPLITS = 5000
# Fewest items per split that decide and verdict accept: `items` are the recall items (seeded defects, task
# assertions that are not guards, rubric items), `guards` the guard assertions plus negative fixtures. With 20
# deterministic items in fixtures of equal size one item is worth the minimum gain (1 / RECALL_GAIN); rubric items
# count toward the minimum but not toward the fixture score, and an item of a small fixture weighs more.
MIN_ITEMS = {"dev": {"items": 20, "guards": 10}, "holdout": {"items": 12, "guards": 6}}
# Most fixtures per split (seeded, negative and task alike) without an explicit --max-fixtures: few dense fixtures are
# cheaper to author, review and run; the items and guards inside a fixture are not limited (only MIN_ITEMS applies).
MAX_FIXTURES = 3
# Coverage of the score interval that verdict prints with more than one run.
INTERVAL = 1 - 2 * ALPHA
LOW_CONFIDENCE = "low confidence (one run, no significance test)"
# Judge calls per run (one call grades every rubric item of the split), like DEFAULT_RUNS one by default: one verdict cannot show disagreement, so
# rubric instability is measured only when the caller asks for more (every extra repeat costs one judge call per arm and
# run).
DEFAULT_JUDGE_REPEATS = 1
# Left out of every skill copy besides the --skill-ignore patterns; the target's own eval tasks (evals/, eval.yaml)
# would show the skill arm what it is tested on.
DEFAULT_SKILL_IGNORE = ("__pycache__", "*.pyc", "evals", "eval.yaml")
# Most executor and judge launches, retries included, one loop_state command or run_arms call may start without an
# explicit --max-launches. At the MAX_FIXTURES cap of 3 per split and 1 run: 3 seeded fixtures share 1 launch per arm
# (2 for a baseline); 3 task fixtures with rubric items need 3 executor launches and one judge call per repeat per
# arm, so 4 with one repeat and 6 with 3 (12 for a baseline, 18 for the 3 arms of finish); that finish with 5 runs
# (90) does not fit.
MAX_LAUNCHES = 40


class InvalidInput(Exception):
    """Input is missing, unreadable or malformed (exit 2)."""


class Estimate(InvalidInput):
    """--max-launches 0 asked only for the launch count; the caller prints it as is and exits 2 without running."""


class IntegrityViolation(Exception):
    """A rule that protects the evaluation was broken (exit 3)."""


def load_json(path: str, what: str) -> dict:
    try:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
    except OSError as exc:
        raise InvalidInput(f"cannot read {what} {path}: {exc.strerror}") from exc
    except json.JSONDecodeError as exc:
        raise InvalidInput(f"{what} {path} is not valid JSON: {exc}") from exc
    if not isinstance(data, dict):
        raise InvalidInput(f"{what} {path} must be a JSON object")
    return data


def parse_ranges(fid: str, entry: object, what: str) -> tuple[str, list]:
    """Return (id, [(lo, hi), ...]) of one defect or guard entry {"id": ..., "lines": [[lo, hi], ...]}."""
    if not isinstance(entry, dict):
        raise InvalidInput(f"fixture {fid}: every {what} must be an object")
    eid, ranges = entry.get("id"), entry.get("lines")
    if not isinstance(eid, str) or not isinstance(ranges, list) or not ranges:
        raise InvalidInput(f"fixture {fid}: {what} needs id and non-empty lines")
    try:
        pairs = [(int(lo), int(hi)) for lo, hi in ranges]
    except (TypeError, ValueError) as exc:
        raise InvalidInput(f"fixture {fid}: bad line range for {eid}") from exc
    if any(lo > hi for lo, hi in pairs):
        raise InvalidInput(f"fixture {fid}: range start after end for {eid}")
    return eid, pairs


def parse_fixtures(path: str, split: str | None = None) -> tuple[dict, dict, dict, dict]:
    """Return ({defect_id: (fixture, [(lo, hi), ...])}, {guard id: (fixture, ranges or None)}, {fixture id: line count},
    {fixture id: source path}).

    A guard is a region that must draw no finding: each `guards` entry of a seeded fixture (its ranges), and of a
    negative fixture, which guards its whole file (ranges None); a negative fixture without `guards` is one guard
    (id = fixture id). With `split`, only fixtures of that split are kept; a finding for any other fixture is ignored.
    """
    data = load_json(path, "fixtures")
    defects, guards, lengths, files, seen = {}, {}, {}, {}, set()
    for fx in data.get("fixtures", []):
        if not isinstance(fx, dict) or not isinstance(fx.get("id"), str):
            raise InvalidInput("every fixture must be an object with a string id")
        fid = fx["id"]
        if fid in seen:
            raise InvalidInput(f"duplicate fixture id {fid}")
        seen.add(fid)
        if split is not None and fx.get("split") != split:
            continue
        if fx.get("kind") == "task":
            continue  # scored by tasks.py
        if isinstance(fx.get("file"), str):
            files[fid] = str(Path(path).parent / fx["file"])
        length = fx.get("length")
        if length is not None:
            if not is_int(length) or length < 1:
                raise InvalidInput(f"fixture {fid}: length must be a positive integer")
            lengths[fid] = length
        if fx.get("kind") == "negative" and fx.get("defects"):
            raise InvalidInput(f"fixture {fid}: a negative fixture cannot list defects")
        for d in fx.get("defects", []):
            did, ranges = parse_ranges(fid, d, "defect")
            if did in defects:
                raise InvalidInput(f"duplicate defect id {did}")
            defects[did] = (fid, ranges)
        negative = fx.get("kind") == "negative"
        entries = fx.get("guards", [])
        if not isinstance(entries, list):
            raise InvalidInput(f"fixture {fid}: guards must be a list")
        mine = [r for d in fx.get("defects", []) for r in defects[d["id"]][1]]
        for g in entries:
            gid, ranges = parse_ranges(fid, g, "guard")
            if gid in guards or gid in defects:
                raise InvalidInput(f"duplicate guard id {gid}")
            if any(lo < 1 or hi > lengths.get(fid, hi) for lo, hi in ranges):
                raise InvalidInput(f"fixture {fid}: guard {gid} has a line outside 1..length")
            if any(lo <= dhi and dlo <= hi for lo, hi in ranges for dlo, dhi in mine):
                raise InvalidInput(f"fixture {fid}: guard {gid} overlaps a defect range")
            guards[gid] = (fid, None if negative else ranges)
        if negative and not entries:
            guards[fid] = (fid, None)
    return defects, guards, lengths, files


def in_ranges(finding: dict, fixture: str, ranges: list) -> bool:  # finding is a dict (checked in cmd_score)
    line = finding.get("line")
    return (
        finding.get("fixture") == fixture
        and isinstance(line, int)
        and not isinstance(line, bool)
        and any(lo <= line <= hi for lo, hi in ranges)
    )


def resolve_snippets(findings: list, files: dict, sources: dict) -> int:
    """Replace each finding's line by the line holding its `snippet`; return how many were resolved.

    Executors cite correct code but often miscount lines, so a verbatim snippet is the anchor.
    Among several matching lines the one nearest to the reported line wins.
    """
    resolved = 0
    for f in findings:
        snippet, fid = f.get("snippet"), f.get("fixture")
        if not isinstance(snippet, str) or not snippet.strip() or fid not in files:
            continue
        if fid not in sources:
            try:
                sources[fid] = Path(files[fid]).read_text(encoding="utf-8").replace("\r\n", "\n").split("\n")
            except OSError as exc:
                raise InvalidInput(f"cannot read fixture source {files[fid]}: {exc.strerror}") from exc
        want = snippet.strip()
        numbered = list(enumerate(sources[fid], 1))
        hits = [n for n, text in numbered if text.strip() == want]
        if not hits and len(want) >= 8:  # a short snippet would match unrelated lines
            hits = [n for n, text in numbered if want in text]
            hits = hits if len(hits) == 1 else []
        if not hits:
            continue
        line = f.get("line")
        f["line"] = min(hits, key=lambda n: abs(n - line)) if is_int(line) else hits[0]
        resolved += 1
    return resolved


def score_seeded(args: argparse.Namespace, defects: dict, guards: dict, lengths: dict, files: dict) -> dict:
    if not args.findings:
        raise InvalidInput("--findings is required when the split has seeded-defect fixtures")
    sources: dict = {}
    scope = {fid for fid, _ in defects.values()} | {fid for fid, _ in guards.values()}
    run_files = sorted(Path(args.findings).glob("*.json"))
    if not run_files:
        raise InvalidInput(f"no findings files in {args.findings}")
    run_hits: dict = {did: [] for did in defects}
    run_negatives = []
    off_target = unanchored = snippet_resolved = total = 0
    for path in run_files:
        findings = load_json(str(path), "findings").get("findings")
        if not isinstance(findings, list):
            raise InvalidInput(f"{path}: 'findings' must be a list")
        if not all(isinstance(f, dict) for f in findings):
            raise InvalidInput(f"{path}: every finding must be an object")
        snippet_resolved += resolve_snippets(findings, files, sources)
        findings = [f for f in findings if f.get("fixture") in scope]
        total += len(findings)
        for did, (fid, ranges) in defects.items():
            run_hits[did].append(1 if any(in_ranges(f, fid, ranges) for f in findings) else 0)
        run_negatives.append(0)
        for f in findings:
            line = f.get("fixture") in lengths and f.get("line")
            if any(f.get("fixture") == fid and (rs is None or in_ranges(f, fid, rs)) for fid, rs in guards.values()):
                run_negatives[-1] += 1  # a finding on a guard (a negative fixture is all guard) is a false positive
            elif is_int(line) and line > lengths[f["fixture"]]:
                unanchored += 1  # the line number lies beyond the file, so it names no code
            elif not any(in_ranges(f, fid, rs) for fid, rs in defects.values()):
                off_target += 1
    return {
        "runs": [p.stem for p in run_files],
        "run_hits": run_hits,
        "run_negatives": run_negatives,
        "off_target": off_target,
        "unanchored": unanchored,
        "snippet_resolved": snippet_resolved,
        "total_findings": total,
    }


def cmd_score(args: argparse.Namespace) -> None:
    defects, guards, lengths, files = parse_fixtures(args.fixtures, args.split)
    try:
        tasks = task_fixtures.parse_tasks(args.fixtures, args.split, set(defects))
    except task_fixtures.TaskInvalid as exc:
        raise InvalidInput(str(exc)) from exc
    positives = sum(1 for t in tasks.values() for a in t["assertions"] if not a.get("guard"))
    if not defects and not positives and not any(t["rubric"] for t in tasks.values()):
        raise InvalidInput(f"fixtures define no defects for split {args.split}")
    metrics: dict = {}
    run_hits: dict = {}
    run_negatives: list = []
    runs = None
    fixture_of, counts = count_items(defects, guards, tasks)
    if defects or guards:
        seeded = score_seeded(args, defects, guards, lengths, files)
        seeded_runs, run_hits, run_negatives = seeded.pop("runs"), seeded.pop("run_hits"), seeded.pop("run_negatives")
        runs = len(seeded_runs)
        metrics.update(seeded)
    if tasks:
        if not args.task_runs:
            raise InvalidInput("--task-runs is required when the split has task fixtures")
        try:
            scored = task_fixtures.score_assertions(tasks, args.task_runs)
            names = [p.name for p in task_fixtures.run_dirs(args.task_runs)]
            if runs is not None and seeded_runs != names:  # negatives add up run by run, so the runs must be the same
                raise InvalidInput(f"seeded runs ({', '.join(seeded_runs)}) and task runs ({', '.join(names)}) differ")
            run_negatives = [a + b for a, b in zip(run_negatives or [0] * scored["runs"], scored["run_negatives"], strict=True)]
            runs = scored["runs"]
            if set(scored["run_hits"]) & set(run_hits):
                raise InvalidInput("a task assertion id repeats a defect id")
            run_hits.update(scored["run_hits"])
            metrics.update(task_fixtures.score_rubric(tasks, args.judgments, runs))
        except task_fixtures.TaskInvalid as exc:
            raise InvalidInput(str(exc)) from exc
    hits = {did: sum(v) for did, v in run_hits.items()}
    recall = round(sum(hits.values()) / (runs * len(hits)), 4) if hits else 0.0
    metrics.update(
        {
            "runs": runs,
            "recall": recall,
            "defect_hits": hits,
            "negative_findings": sum(run_negatives),
            "run_hits": run_hits,
            "run_negatives": run_negatives,
            "fixture_of": fixture_of,
            "item_counts": counts,
            "split": args.split,
        }
    )
    write_text(args.out, json.dumps(metrics, indent=2) + "\n")


def count_items(defects: dict, guards: dict, tasks: dict) -> tuple[dict, dict]:
    """Return the fixture of each scored item, the item and guard counts of MIN_ITEMS and the fixture count of
    MAX_FIXTURES."""
    fixture_of = {did: fid for did, (fid, _) in defects.items()}
    every = {fid for fid, _ in defects.values()} | {fid for fid, _ in guards.values()} | set(tasks)
    counts = {"items": len(defects), "guards": len(guards), "fixtures": len(every)}
    for fid, task in tasks.items():
        items = [a["id"] for a in task["assertions"] if not a.get("guard")] + [r["id"] for r in task["rubric"]]
        fixture_of.update(dict.fromkeys(items, fid))
        counts["items"] += len(items)
        counts["guards"] += sum(1 for a in task["assertions"] if a.get("guard"))
    return fixture_of, counts


def split_counts(fixtures: str, split: str) -> dict:
    """The item, guard and fixture counts of one split of a fixtures file, as score records them."""
    defects, guards, _, _ = parse_fixtures(fixtures, split)
    try:
        tasks = task_fixtures.parse_tasks(fixtures, split, set(defects))
    except task_fixtures.TaskInvalid as exc:
        raise InvalidInput(str(exc)) from exc
    return count_items(defects, guards, tasks)[1]


def check_plan(fixtures: str, split: str, runs: int, max_fixtures: int) -> None:
    """Refuse, before any run is spent, a measurement that decide and verdict would refuse for its size."""
    check_minimums(runs, split_counts(fixtures, split), split, max_fixtures)


def launches(fixtures: str, split: str, arms: int, runs: int, judge_repeats: int) -> int:
    """Executor and judge launches of measuring `arms` arms on a split, as run_arms.py starts them: per arm and run,
    one review launch for all seeded-defect fixtures together, one per task fixture, and judge_repeats judge calls
    when any task fixture has rubric items (one call judges every rubric fixture of the run). Retries are not counted: they spend only what the budget leaves above this count."""
    if judge_repeats < 1:
        raise InvalidInput("--judge-repeats must be at least 1")
    defects, guards, _, _ = parse_fixtures(fixtures, split)
    try:
        tasks = task_fixtures.parse_tasks(fixtures, split, set(defects))
    except task_fixtures.TaskInvalid as exc:
        raise InvalidInput(str(exc)) from exc
    per_run = (1 if defects or guards else 0) + len(tasks) + judge_repeats * any(t["rubric"] for t in tasks.values())
    return arms * runs * per_run


def skill_ignore(patterns: tuple[str, ...] = ()):
    """The one ignore rule of the skill copies: DEFAULT_SKILL_IGNORE and the caller's patterns, by name at any depth."""
    return shutil.ignore_patterns(*DEFAULT_SKILL_IGNORE, *patterns)


def check_launches(count: int, budget: int) -> None:
    """Refuse (fail closed) a measurement that would start more launches than the budget the caller allowed; a budget
    of 0 asks only for the count (Estimate)."""
    if budget == 0 and count > 0:
        raise Estimate(f"launches: {count} (estimate; --max-launches 0 asked for no run)")
    if count > budget:
        raise InvalidInput(
            f"this measurement needs {count} executor and judge launches, above the budget of {budget}; show the "
            f"estimate to the user and pass --max-launches {count} or more only with their consent (a budget above the "
            "count leaves room for retries of failed runs; at the count, a failed run is not retried)"
        )


def write_text(path: str, text: str) -> None:
    try:
        Path(path).write_text(text, encoding="utf-8")
    except OSError as exc:
        raise InvalidInput(f"cannot write {path}: {exc.strerror}") from exc


def load_metrics(path: str) -> dict:
    data = load_json(path, "metrics")
    for key in ("runs", "recall", "defect_hits", "negative_findings"):
        if key not in data:
            raise InvalidInput(f"metrics {path} lacks '{key}'")
    hits = data["defect_hits"]
    if not isinstance(hits, dict) or not all(is_int(v) for v in hits.values()) or (not hits and "rubric_hits" not in data):
        raise InvalidInput(f"metrics {path}: defect_hits must be a non-empty object of integers")
    rubric = data.get("rubric_hits")
    if rubric is not None and (not isinstance(rubric, dict) or not rubric or not all(is_int(v) for v in rubric.values())):
        raise InvalidInput(f"metrics {path}: rubric_hits must be a non-empty object of integers")
    if rubric is not None and not isinstance(data.get("rubric_unstable", []), list):
        raise InvalidInput(f"metrics {path}: rubric_unstable must be a list")
    if not is_int(data["runs"]) or not is_int(data["negative_findings"]):
        raise InvalidInput(f"metrics {path}: runs and negative_findings must be integers")
    if data["runs"] <= 0:
        raise InvalidInput(f"metrics {path}: metrics need at least one run")
    if isinstance(data["recall"], bool) or not isinstance(data["recall"], (int, float)):
        raise InvalidInput(f"metrics {path}: recall must be a number")
    # The decision tests whole runs, so a file without per-run data cannot be decided on (re-score it).
    check_runs(path, data, "run_hits", "defect_hits")
    if rubric is not None:
        check_runs(path, data, "rubric_run_hits", "rubric_hits")
    neg = data.get("run_negatives")
    if not isinstance(neg, list) or len(neg) != data["runs"] or not all(is_int(v) and v >= 0 for v in neg):
        raise InvalidInput(f"metrics {path}: run_negatives must list one count per run; re-score with tally.py score")
    if sum(neg) != data["negative_findings"]:
        raise InvalidInput(f"metrics {path}: run_negatives do not add up to negative_findings")
    fixture_of = data.get("fixture_of")
    if (
        not isinstance(fixture_of, dict)
        or not all(isinstance(v, str) for v in fixture_of.values())
        or not set(hits) <= set(fixture_of)
    ):
        raise InvalidInput(f"metrics {path}: fixture_of must map every item id to its fixture; re-score with tally.py score")
    counts = data.get("item_counts")
    if not isinstance(counts, dict) or not all(is_int(counts.get(k)) for k in ("items", "guards", "fixtures")):
        raise InvalidInput(f"metrics {path}: item_counts needs integer items, guards and fixtures; re-score with tally.py score")
    return data


def check_runs(path: str, data: dict, key: str, totals: str) -> None:
    """Require one 0/1 entry per run for every id of `totals`, adding up to its count."""
    per_run = data.get(key)
    if not isinstance(per_run, dict) or set(per_run) != set(data[totals]):
        raise InvalidInput(f"metrics {path}: {key} must cover the ids of {totals}; re-score with tally.py score")
    for item, row in per_run.items():
        if not isinstance(row, list) or len(row) != data["runs"] or any(v not in (0, 1) or isinstance(v, bool) for v in row):
            raise InvalidInput(f"metrics {path}: {key}[{item}] must hold one 0 or 1 per run")
        if sum(row) != data[totals][item]:
            raise InvalidInput(f"metrics {path}: {key}[{item}] does not add up to {totals}[{item}]")


def is_int(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def read_ledger(path: str) -> list:
    p = Path(path)
    if not p.exists():
        return []
    try:
        entries = [json.loads(line) for line in p.read_text(encoding="utf-8").splitlines() if line.strip()]
    except (OSError, json.JSONDecodeError) as exc:
        raise InvalidInput(f"ledger {path} is unreadable: {exc}") from exc
    if not all(isinstance(e, dict) for e in entries):
        raise InvalidInput(f"ledger {path} has a line that is not an object")
    return entries


def run_rows(m: dict, ids: list, weights: dict, stable: list) -> list:
    """One row per run: (weighted deterministic hits, negative findings, stable rubric hits, then the hit of each id)."""
    return [
        (
            sum(weights[d] * m["run_hits"][d][i] for d in ids),
            m["run_negatives"][i],
            sum(m["rubric_run_hits"][r][i] for r in stable),
            *(m["run_hits"][d][i] for d in ids),
        )
        for i in range(m["runs"])
    ]


def relabelings(total: int, size: int) -> tuple[list, bool]:
    """Every choice of `size` of `total` runs as the new arm, or a fixed-seed sample when there are too many."""
    if math.comb(total, size) <= EXACT_SPLITS:
        return list(itertools.combinations(range(total), size)), True
    rng = random.Random(0)  # noqa: S311 - fixed-seed statistical sampling, not security; the same metrics always give the same decision
    return [rng.sample(range(total), size) for _ in range(SAMPLED_SPLITS)], False


def compare(old: dict, new: dict) -> dict:
    """Paired comparison of two measurements of the same items (equal run counts): the changes and their p-values.

    The score is the mean over fixtures of the share of each fixture's deterministic items hit; integer weights (the
    least common multiple of the fixture sizes over each fixture's size) keep it exact. Under "no change" the 2N runs
    are exchangeable, so each p-value is the share of relabelings of whole runs whose difference is at least as
    extreme as the observed one. With one run per arm the p-values are not informative (two relabelings).
    """
    ids = sorted(old["defect_hits"])
    fixture_of = old["fixture_of"]
    sizes = collections.Counter(fixture_of[d] for d in ids)
    lcm = math.lcm(*sizes.values()) if sizes else 1
    weights = {d: lcm // sizes[fixture_of[d]] for d in ids}
    has_rubric = "rubric_hits" in old and "rubric_hits" in new
    unstable = set(old.get("rubric_unstable", [])) | set(new.get("rubric_unstable", []))
    stable = sorted(r for r in old.get("rubric_hits", {}) if r not in unstable) if has_rubric else []
    rows = run_rows(old, ids, weights, stable) + run_rows(new, ids, weights, stable)
    runs = old["runs"]
    grand = [sum(col) for col in zip(*rows, strict=True)]

    def stats(chosen) -> tuple:  # new minus old: score, negative findings, rubric hits; then the largest loss of one id
        part = [sum(col) for col in zip(*(rows[i] for i in chosen), strict=True)]
        diff = [2 * a - g for a, g in zip(part, grand, strict=True)]
        return diff[0], diff[1], diff[2], max((-x for x in diff[3:]), default=0)

    observed = stats(range(runs, 2 * runs))
    draws, exact = relabelings(2 * runs, runs)
    null = [stats(c) for c in draws]

    def p(k: int, upper: bool) -> float:
        n = sum(1 for s in null if (s[k] >= observed[k] if upper else s[k] <= observed[k]))
        return n / len(null) if exact else (n + 1) / (len(null) + 1)  # unrounded: compared with ALPHA as it is

    scale = runs * len(sizes) * lcm or 1
    spread = sorted(s[0] for s in null)
    hi, lo = spread[math.ceil((1 - ALPHA) * len(spread)) - 1], spread[int(ALPHA * len(spread))]
    score_delta = round(observed[0] / scale, 4)
    return {
        "score_delta": score_delta,
        # interval of the score change with coverage INTERVAL (null spread shifted to the observed change)
        "score_interval": (round(score_delta - hi / scale, 4), round(score_delta - lo / scale, 4)),
        "fp_delta": observed[1],
        "rubric_delta": (round(observed[2] / (runs * len(stable)), 4) if stable else 0.0) if has_rubric else None,
        "worst_drop": observed[3],
        "p_score_up": p(0, True),
        "p_score_down": p(0, False),
        "p_fp_up": p(1, True),
        "p_fp_down": p(1, False),
        "p_rubric_up": p(2, True),
        "p_rubric_down": p(2, False),
        "p_drop": p(3, True),
    }


def loss_limit(runs: int) -> int:
    return max(1, math.ceil(LOSS_SHARE * runs))


def decide(old: dict, new: dict, old_bytes: int, new_bytes: int) -> tuple[str, list, str | None]:
    """Return (keep|revert, reasons, confidence): the first rule whose effect reaches its minimum decides.

    Losses come first, so a keep means no item lost and no negative finding was added (LOSS_SHARE). Confidence is
    LOW_CONFIDENCE with one run; with more runs it is None when the deciding effect has p <= ALPHA, else a label with p
    (a tie has no test, so it is always labelled).
    """
    c, runs = compare(old, new), old["runs"]
    score, fp, rubric, drop, limit = c["score_delta"], c["fp_delta"], c["rubric_delta"], c["worst_drop"], loss_limit(runs)
    rules = [
        (drop >= limit, "p_drop", "revert", f"an item lost {drop} of {runs} hits"),
        (fp >= limit, "p_fp_up", "revert", f"negative findings grew by {fp}"),
        (score <= -RECALL_GAIN, "p_score_down", "revert", f"fixture score fell by {-score:.2f}"),
        (score >= RECALL_GAIN, "p_score_up", "keep", f"fixture score gained {score:.2f}"),
        (
            rubric is not None and rubric <= -RUBRIC_GAIN,
            "p_rubric_down",
            "revert",
            f"rubric pass rate fell by {-(rubric or 0):.2f}",
        ),
        # a rubric (model-judged) gain counts only with no score loss in the deterministic assertions
        (
            rubric is not None and rubric >= RUBRIC_GAIN and score >= 0,
            "p_rubric_up",
            "keep",
            f"rubric pass rate gained {rubric or 0:.2f} without losing fixture score",
        ),
        (-fp >= limit and score >= 0, "p_fp_down", "keep", f"negative findings fell by {-fp} without losing fixture score"),
    ]
    for reached, key, verdict, reason in rules:
        if reached:
            if runs == 1:
                return verdict, [reason], LOW_CONFIDENCE
            p = c[key]
            return verdict, [f"{reason} (p={p:.3f})"], None if p <= ALPHA else f"low confidence (p={p:.3f})"
    reasons = [
        f"no change reached its minimum: fixture score {score:+.2f} (keep at +{RECALL_GAIN:.2f}, revert at "
        f"-{RECALL_GAIN:.2f}), negative findings {fp:+d} and largest item loss {max(drop, 0)} (each reverts at {limit})"
        + ("" if rubric is None else f", rubric pass rate {rubric:+.2f} (keep or revert at {RUBRIC_GAIN:.2f})")
    ]
    confidence = LOW_CONFIDENCE if runs == 1 else "low confidence (tie, no test)"
    # size breaks only a clean tie: a regression below the minimums must not buy a keep with bytes
    clean = score >= 0 and drop <= 0 and fp <= 0 and (rubric is None or rubric >= 0)
    if clean and old_bytes > 0 and (old_bytes - new_bytes) / old_bytes >= SHRINK_RATIO:
        return "keep", reasons + [f"tie; skill is {SHRINK_RATIO:.0%} or more smaller"], confidence
    return "revert", reasons + ["tie and not shorter, or a regression below the minimums"], confidence


def effect(old: dict, new: dict) -> dict:
    """What the new arm changed, for the decision file: the fixture score delta and the items it gained or lost."""
    before = {**old["defect_hits"], **old.get("rubric_hits", {})}
    after, runs, c = {**new["defect_hits"], **new.get("rubric_hits", {})}, old["runs"], compare(old, new)
    moved = [(i, before[i], after.get(i, 0)) for i in sorted(before)]
    return {
        "fixture_score": c["score_delta"],
        "negative_findings": c["fp_delta"],
        "gained": [f"{i} {a}->{b}/{runs}" for i, a, b in moved if b > a],
        "lost": [f"{i} {a}->{b}/{runs}" for i, a, b in moved if b < a],
    }


def check_size(m: dict, split: str, max_fixtures: int) -> None:
    """Refuse metrics of another split, with fewer items than MIN_ITEMS or more fixtures than max_fixtures."""
    if m.get("split") != split:
        raise InvalidInput(f"metrics were scored for split {m.get('split')}, not {split}; score with --split {split}")
    check_minimums(m["runs"], m["item_counts"], split, max_fixtures)


def check_fixtures(count: int, split: str, max_fixtures: int) -> None:
    """Refuse a split with more fixtures than max_fixtures (default MAX_FIXTURES)."""
    if max_fixtures < 1:
        raise InvalidInput("--max-fixtures must be at least 1")
    if count > max_fixtures:
        raise InvalidInput(
            f"split {split} has {count} fixtures, above the limit of {max_fixtures}; merge fixtures into denser ones "
            f"(the items and guards inside a fixture are not limited), or pass --max-fixtures {count} only with the "
            "user's consent"
        )


def check_minimums(runs: int, have: dict, split: str, max_fixtures: int) -> None:
    if runs < 1:
        raise InvalidInput("a measurement needs at least one run per arm")
    check_fixtures(have["fixtures"], split, max_fixtures)
    need = MIN_ITEMS[split]
    if any(have[k] < need[k] for k in need):
        raise InvalidInput(
            f"split {split} has {have['items']} items and {have['guards']} guards; a decision needs at least "
            f"{need['items']} and {need['guards']} (add items to the fixtures)"
        )


def check_comparable(old: dict, new: dict) -> None:
    """Refuse two measurements that were not made under the same conditions (exit 2: measure them again alike)."""
    if old["runs"] != new["runs"]:
        raise InvalidInput(f"old has {old['runs']} runs but new has {new['runs']}; counts are not comparable")
    if set(old["defect_hits"]) != set(new["defect_hits"]):
        raise InvalidInput("old and new metrics cover different defect ids")
    if set(old.get("rubric_hits", {})) != set(new.get("rubric_hits", {})):
        raise InvalidInput("old and new metrics cover different rubric items")
    if old.get("split") != new.get("split"):
        raise InvalidInput("old and new metrics were scored on different splits")
    if old["item_counts"] != new["item_counts"] or old["fixture_of"] != new["fixture_of"]:
        raise InvalidInput("old and new metrics were scored on different fixture sets")
    for key in ("judge_model", "judge_repeats"):
        if old.get(key) != new.get(key):
            raise InvalidInput(f"old and new metrics were judged with different {key}: {old.get(key)!r} vs {new.get(key)!r}")


def at_ceiling(m: dict) -> bool:
    """True when an arm leaves no room for a clear gain: no false positives and every measured part near full marks."""
    if m["negative_findings"] != 0:
        return False
    if m["defect_hits"] and round(m["recall"], 4) < round(1 - RECALL_GAIN, 4):
        return False
    return "rubric_hits" not in m or round(m.get("rubric_recall") or 0.0, 4) >= round(1 - RUBRIC_GAIN, 4)


# One bullet per table column, printed under the table for the columns it has.
LEGEND = {
    "Fixture score (decides)": "per fixture, the share of its items hit per run, averaged over fixtures; it decides"
    " keep or revert, so a large fixture does not outweigh small ones",
    "Recall (all items pooled)": "the share of all items hit, pooled, so a large fixture moves it more",
    "Negative findings": "findings on a guard or in a negative fixture (false alarms)",
    "Off-target findings": "findings that hit no item and no guard",
    "Unanchored": "findings on a line beyond the file, so they name no code",
    "Rubric recall": "the share of rubric items the judge passed",
}
# Plain words after each verdict label; the labels themselves stay as documented.
PLAIN = {
    "skill helps": "it did clearly better than the bare model",
    "skill does not help": "it did not do clearly better than the bare model",
    "inconclusive: fixtures too easy": "the bare model already hits almost every item, so these fixtures cannot show"
    " what the skill adds",
    "improved": "the changed skill did clearly better than the original",
    "no change": "the changed skill did not do clearly better than the original",
    "not measured": "no changed skill was measured",
}


def fixture_score(m: dict) -> float | None:
    """The score that decides (see compare): mean over fixtures of the share of each fixture's items hit per run."""
    shares: dict = {}
    for item, hits in m["defect_hits"].items():
        shares.setdefault(m["fixture_of"][item], []).append(hits / m["runs"])
    return sum(sum(s) / len(s) for s in shares.values()) / len(shares) if shares else None


def cell(m: dict, key: str) -> str:
    value = m.get(key)
    if value is None:
        return "n/a"
    return f"{value:.2f}" if isinstance(value, float) else str(value)


def cmd_verdict(args: argparse.Namespace) -> None:
    bare, original = load_metrics(args.bare), load_metrics(args.original)
    final = load_metrics(args.final) if args.final else original
    check_comparable(bare, original)
    check_comparable(original, final)
    check_size(bare, args.split, args.max_fixtures)
    value = "inconclusive: fixtures too easy" if at_ceiling(bare) else "skill does not help"
    helps = decide(bare, original, 0, 0)
    improved = decide(original, final, args.original_bytes, args.final_bytes) if args.final else None
    if not at_ceiling(bare) and helps[0] == "keep":  # bare has no bytes, so the size tie-break never applies
        value = "skill helps"
    confidence = sorted({d[2] for d in (helps, improved) if d and d[2]})
    arms = {"bare": bare, "original": original, "final": final}
    arms = {name: {**m, "fixture_score": fixture_score(m)} for name, m in arms.items()}
    columns = [
        ("Runs", "runs"),
        ("Fixture score (decides)", "fixture_score"),
        ("Recall (all items pooled)", "recall"),
        ("Negative findings", "negative_findings"),
        ("Off-target findings", "off_target"),
        ("Unanchored", "unanchored"),
    ]
    if any("rubric_hits" in m for m in arms.values()):
        columns.append(("Rubric recall", "rubric_recall"))
    lines = [
        "| Arm | " + " | ".join(c for c, _ in columns) + " |",
        "| --- | " + " | ".join("---" for _ in columns) + " |",
    ]
    lines += [f"| {name} | " + " | ".join(cell(m, k) for _, k in columns) + " |" for name, m in arms.items()]
    lines += ["", *(f"- {c}: {LEGEND[c]}" for c, _ in columns if c in LEGEND)]
    missed = [
        f"{did}: {name} hit {n}/{m['runs']}"
        for name, m in arms.items()
        for hits in (m["defect_hits"], m.get("rubric_hits", {}))
        for did, n in hits.items()
        if n * 2 < m["runs"]
    ]
    lines += ["", *missed] if missed else []
    lines += fixture_spread(arms)
    changes = [("bare -> original", bare, original)] + ([("original -> final", original, final)] if args.final else [])
    lines += ["", *(change_line(label, a, b) for label, a, b in changes), ""]
    change = "improved" if improved and improved[0] == "keep" else "no change"
    said = [f"{value} ({PLAIN[value]})", f"{change} ({PLAIN[change if args.final else 'not measured']})"]
    lines.append(f"**Verdict ({args.split}):** " + "; ".join([*said, *confidence]))
    write_text(args.out, "\n".join(lines) + "\n")


def fixture_spread(arms: dict) -> list:
    """Name fixtures that separate no arm: every arm hit all their items in every run, or no arm ever hit one."""
    by_fixture: dict = {}
    for item, fid in arms["bare"]["fixture_of"].items():
        by_fixture.setdefault(fid, []).append(item)
    lines = []
    for fid, items in sorted(by_fixture.items()):
        rates = [
            sum({**m["defect_hits"], **m.get("rubric_hits", {})}.get(i, 0) for i in items) / (m["runs"] * len(items))
            for m in arms.values()
        ]
        if min(rates) == 1:
            lines.append(f"{fid}: every arm hit every item in every run (does not discriminate; replace it with a harder one)")
        elif max(rates) == 0:
            lines.append(f"{fid}: no arm hit any item (check the fixture's ranges or prompt before trusting it)")
    return ["", *lines] if lines else []


def change_line(label: str, old: dict, new: dict) -> str:
    c = compare(old, new)
    if old["runs"] == 1:
        return f"{label}: fixture score {c['score_delta']:+.2f} (one run: no interval); negative findings {c['fp_delta']:+d}"
    lo, hi = c["score_interval"]
    p = c["p_score_down"] if c["score_delta"] < 0 else c["p_score_up"]  # p of the observed direction
    return (
        f"{label}: fixture score {c['score_delta']:+.2f} ({INTERVAL:.0%} interval {lo:+.2f} to {hi:+.2f}, p={p:.3f}); "
        f"negative findings {c['fp_delta']:+d}"
    )


def cmd_decide(args: argparse.Namespace) -> None:
    if args.round < 1 or args.max_rounds < 1:
        raise InvalidInput("--round and --max-rounds must be at least 1")
    if Path(args.old).resolve() == Path(args.new).resolve():
        raise IntegrityViolation("the same metrics file is passed as old and new")
    old, new = load_metrics(args.old), load_metrics(args.new)
    ledger = read_ledger(args.ledger)
    entry_key = {"phase": args.phase, "round": args.round}
    if args.phase == "holdout" and any(e.get("phase") == "holdout" for e in ledger):
        raise IntegrityViolation("holdout was already used for this ledger")
    if any((e.get("phase"), e.get("round")) == (args.phase, args.round) for e in ledger):
        raise IntegrityViolation(f"round {args.round} of {args.phase} is already recorded")
    check_comparable(old, new)
    check_size(old, args.phase, args.max_fixtures)
    confidence = None
    if args.phase == "dev" and args.round > args.max_rounds:
        verdict, reasons = "stop", [f"round {args.round} exceeds max {args.max_rounds}"]
    else:
        verdict, reasons, confidence = decide(old, new, args.old_bytes, args.new_bytes)
        recent = [e.get("decision") for e in ledger if e.get("phase") == "dev"][-1:]
        if args.phase == "dev" and verdict == "revert" and recent == ["revert"]:
            verdict, reasons = "stop", reasons + ["second revert in a row"]
    result = {"decision": verdict, "reasons": reasons, "confidence": confidence, "effect": effect(old, new), **entry_key}
    write_text(args.out, json.dumps(result, indent=2) + "\n")
    try:
        with Path(args.ledger).open("a", encoding="utf-8") as fh:
            fh.write(json.dumps({**entry_key, "decision": verdict}) + "\n")
    except OSError as exc:
        Path(args.out).unlink(missing_ok=True)  # an unrecorded decision must not stay on disk
        raise InvalidInput(f"cannot append to ledger {args.ledger}: {exc.strerror}") from exc


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    score = sub.add_parser("score", help="compute metrics from findings files")
    score.add_argument("--fixtures", required=True)
    score.add_argument("--findings", help="directory of run JSON files (seeded-defect fixtures)")
    score.add_argument("--task-runs", help="directory of r<N>/ run directories (task fixtures)")
    score.add_argument("--judgments", help="directory of r<N>/<fixture>.j<K>.json judge verdicts (rubric items)")
    score.add_argument("--split", choices=("dev", "holdout"), required=True, help="score only fixtures of this split")
    score.add_argument("--out", required=True)
    dec = sub.add_parser("decide", help="decide keep/revert/stop from two metrics files")
    dec.add_argument("--old", required=True)
    dec.add_argument("--new", required=True)
    dec.add_argument("--old-bytes", type=int, required=True)
    dec.add_argument("--new-bytes", type=int, required=True)
    dec.add_argument("--phase", choices=("dev", "holdout"), required=True)
    dec.add_argument("--round", type=int, required=True)
    dec.add_argument("--ledger", required=True)
    dec.add_argument("--max-rounds", type=int, default=DEFAULT_MAX_ROUNDS)
    dec.add_argument("--max-fixtures", type=int, default=MAX_FIXTURES)
    dec.add_argument("--out", required=True)
    ver = sub.add_parser("verdict", help="compare bare, original and final metrics and label the result")
    ver.add_argument("--bare", required=True)
    ver.add_argument("--original", required=True)
    ver.add_argument("--final", help="the changed skill's metrics; omitted means unchanged")
    ver.add_argument("--original-bytes", type=int, default=0)
    ver.add_argument("--final-bytes", type=int, default=0)
    ver.add_argument("--split", choices=("dev", "holdout"), required=True)
    ver.add_argument("--max-fixtures", type=int, default=MAX_FIXTURES)
    ver.add_argument("--out", required=True)
    return parser


def main(argv: list[str] | None = None) -> int:
    try:
        args = build_parser().parse_args(argv)
    except SystemExit as exc:
        return EXIT_OK if exc.code == 0 else EXIT_INVALID
    try:
        {"score": cmd_score, "decide": cmd_decide, "verdict": cmd_verdict}[args.command](args)
    except InvalidInput as exc:
        print(f"error: {exc}", file=sys.stderr)
        return EXIT_INVALID
    except IntegrityViolation as exc:
        print(f"integrity violation: {exc}", file=sys.stderr)
        return EXIT_INTEGRITY
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main())
