#!/usr/bin/env python3
"""Task fixtures for the skill-tuner scorer: parse, check assertions, aggregate rubric judgments.

Imported by tally.py; it has no command line. A `task` fixture gives the executor a prompt and an input
directory and is scored on what the run leaves behind:

  {"id": "t1", "split": "dev", "kind": "task", "prompt": "...", "inputs": "dev/t1/repo",
   "assertions": [{"id": "t1-A1", "type": "output_matches", "pattern": "parse_args"},
                  {"id": "t1-A2", "type": "output_absent", "pattern": "helper", "guard": true}],
   "rubric": [{"id": "t1-R1", "text": "The Overview names the scanned scope."}]}

Deterministic assertion types (checked here, no model involved):
  file_exists / file_absent  path              relative to the run's work copy of the inputs
  file_contains              path, pattern     regular expression, searched with re.MULTILINE (^ and $ match at line boundaries)
  output_matches / output_absent  pattern      the executor's final answer text
  transcript_matches         pattern           the executor's transcript (tool calls and replies)
  command_exits              argv, code        argv run without a shell in the work copy (default code 0); the
                                               work copy holds what the executor wrote, so the command runs
                                               executor-written files on the host: use only fixed tools, never
                                               a script or test runner that loads files from the work copy

`guard: true` marks a false-positive guard: when it fails, the run adds one negative finding instead of
missing a hit. Rubric items are judged by a separate model (judge.py) and aggregated by majority.
"""

from __future__ import annotations

import json
import re
import subprocess
from pathlib import Path

COMMAND_TIMEOUT = 60
# A rubric item is "stable" when at least this share of its (run, fixture) observations got a unanimous verdict.
AGREEMENT_MIN = 0.7

PATH_TYPES = ("file_exists", "file_absent", "file_contains")
PATTERN_TYPES = ("file_contains", "output_matches", "output_absent", "transcript_matches")
TYPES = ("file_exists", "file_absent", "file_contains", "output_matches", "output_absent", "transcript_matches", "command_exits")


class TaskInvalid(Exception):
    """A task fixture or a judgment file is malformed."""


def is_int(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def safe_relative(rel: object, what: str) -> str:
    if not isinstance(rel, str) or not rel or rel.startswith("/") or ".." in Path(rel).parts:
        raise TaskInvalid(f"{what} must be a relative path without '..': {rel!r}")
    return rel


def parse_assertion(fid: str, raw: object, seen: set) -> dict:
    if not isinstance(raw, dict) or not isinstance(raw.get("id"), str):
        raise TaskInvalid(f"fixture {fid}: every assertion needs a string id")
    aid, kind = raw["id"], raw.get("type")
    if aid in seen:
        raise TaskInvalid(f"duplicate defect id {aid}")
    seen.add(aid)
    if kind not in TYPES:
        raise TaskInvalid(f"fixture {fid}: assertion {aid} has unknown type {kind!r}; known: {', '.join(TYPES)}")
    if kind in PATH_TYPES:
        safe_relative(raw.get("path"), f"fixture {fid}: assertion {aid} path")
    if kind in PATTERN_TYPES:
        pattern = raw.get("pattern")
        if not isinstance(pattern, str) or not pattern:
            raise TaskInvalid(f"fixture {fid}: assertion {aid} needs a pattern")
        try:
            re.compile(pattern)
        except re.error as exc:
            raise TaskInvalid(f"fixture {fid}: assertion {aid} pattern is not a regular expression: {exc}") from exc
    if kind == "command_exits":
        argv = raw.get("argv")
        if not isinstance(argv, list) or not argv or not all(isinstance(a, str) and a for a in argv):
            raise TaskInvalid(f"fixture {fid}: assertion {aid} needs a non-empty argv list of strings")
        if not is_int(raw.get("code", 0)):
            raise TaskInvalid(f"fixture {fid}: assertion {aid} code must be an integer")
    if not isinstance(raw.get("guard", False), bool):
        raise TaskInvalid(f"fixture {fid}: assertion {aid} guard must be true or false")
    return raw


def parse_tasks(fixtures_file: str, split: str | None, taken_ids: set) -> dict:
    """Return {fixture id: {"prompt", "inputs" (Path or None), "assertions", "rubric"}} for the task fixtures of `split`."""
    try:
        data = json.loads(Path(fixtures_file).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise TaskInvalid(f"cannot read fixtures {fixtures_file}: {exc}") from exc
    tasks: dict = {}
    seen = set(taken_ids)
    base = Path(fixtures_file).parent
    for fx in data.get("fixtures", []):
        if not isinstance(fx, dict) or fx.get("kind") != "task":
            continue
        if split is not None and fx.get("split") != split:
            continue
        fid = fx.get("id")
        if not isinstance(fid, str) or not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", fid):
            raise TaskInvalid(f"every task fixture needs an id of letters, digits, '_', '.', '-' (one path component): {fid!r}")
        prompt = fx.get("prompt")
        if not isinstance(prompt, str) or not prompt.strip():
            raise TaskInvalid(f"fixture {fid}: a task fixture needs a prompt")
        inputs = fx.get("inputs")
        if inputs is not None:
            safe_relative(inputs, f"fixture {fid}: inputs")
            src = (base / inputs).resolve()
            if not src.is_dir() or not src.is_relative_to(base.resolve()):
                raise TaskInvalid(f"fixture {fid}: inputs {inputs!r} must be a directory inside the fixtures directory")
        assertions = [parse_assertion(fid, a, seen) for a in fx.get("assertions", [])]
        rubric = []
        for item in fx.get("rubric", []):
            if (
                not isinstance(item, dict)
                or not isinstance(item.get("id"), str)
                or not isinstance(item.get("text"), str)
                or not item["text"].strip()
            ):
                raise TaskInvalid(f"fixture {fid}: every rubric item needs a string id and text")
            if item["id"] in seen:
                raise TaskInvalid(f"duplicate defect id {item['id']}")
            seen.add(item["id"])
            rubric.append({"id": item["id"], "text": item["text"]})
        if not assertions and not rubric:
            raise TaskInvalid(f"fixture {fid}: a task fixture needs assertions or a rubric")
        tasks[fid] = {"prompt": prompt, "inputs": (base / inputs) if inputs else None, "assertions": assertions, "rubric": rubric}
    return tasks


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def check_assertion(a: dict, workdir: Path, answer: str, transcript: str) -> bool:
    """True when the assertion holds for one run; a missing file or an unrunnable command is a failure."""
    kind = a["type"]
    if kind in PATH_TYPES:
        target = (workdir / a["path"]).resolve()
        if not target.is_relative_to(workdir.resolve()):
            return False  # a symlink leading out of the work copy is not evidence
        if kind == "file_exists":
            return target.exists()
        if kind == "file_absent":
            return not target.exists()
        return target.is_file() and re.search(a["pattern"], read_text(target), re.MULTILINE) is not None
    if kind in ("output_matches", "output_absent"):
        found = re.search(a["pattern"], answer, re.MULTILINE) is not None
        return found if kind == "output_matches" else not found
    if kind == "transcript_matches":
        return re.search(a["pattern"], transcript, re.MULTILINE) is not None
    try:
        res = subprocess.run(
            a["argv"], cwd=workdir, stdin=subprocess.DEVNULL, capture_output=True, timeout=COMMAND_TIMEOUT, check=False
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    return res.returncode == a.get("code", 0)


def run_dirs(runs_dir: str) -> list:
    dirs = sorted(p for p in Path(runs_dir).glob("r*") if p.is_dir())
    if not dirs:
        raise TaskInvalid(f"no run directories (r1, r2, ...) in {runs_dir}")
    return dirs


def score_assertions(tasks: dict, runs_dir: str) -> dict:
    """Record per assertion and run whether it held (1) or not (0); a failed guard adds one negative finding to its run."""
    run_hits = {a["id"]: [] for t in tasks.values() for a in t["assertions"] if not a.get("guard")}
    run_negatives = []
    dirs = run_dirs(runs_dir)
    for run in dirs:
        negative = 0
        for fid, task in tasks.items():
            answer = read_text(run / f"{fid}.answer.txt")
            transcript = read_text(run / f"{fid}.transcript.txt")
            for a in task["assertions"]:
                ok = check_assertion(a, run / fid, answer, transcript)
                if a.get("guard"):
                    negative += 0 if ok else 1
                else:
                    run_hits[a["id"]].append(1 if ok else 0)
        run_negatives.append(negative)
    return {
        "runs": len(dirs),
        "hits": {aid: sum(v) for aid, v in run_hits.items()},
        "run_hits": run_hits,
        "negative": sum(run_negatives),
        "run_negatives": run_negatives,
    }


def score_rubric(tasks: dict, judgments_dir: str, runs: int) -> dict:
    """Majority verdict per (run, fixture, item); agreement is the share of unanimous observations, None (not
    measured) when every observation had one verdict, so no item can be found unstable."""
    items = [(fid, r["id"]) for fid, t in tasks.items() for r in t["rubric"]]
    if not items:
        return {}
    if not judgments_dir:
        raise TaskInvalid("rubric items need --judgments (the judge.py output directory)")
    run_hits: dict = {rid: [] for _, rid in items}
    unanimous = {rid: 0 for _, rid in items}
    seen_obs = {rid: 0 for _, rid in items}
    repeated = False
    judged = run_dirs(judgments_dir)
    if len(judged) != runs:
        raise TaskInvalid(f"{judgments_dir} holds {len(judged)} judged runs but the task runs are {runs}; re-run judge.py")
    for run in judged:
        for fid, rid in items:
            votes = []
            for path in sorted(run.glob(f"{fid}.j*.json")):
                try:
                    data = json.loads(path.read_text(encoding="utf-8"))
                except (OSError, ValueError) as exc:
                    raise TaskInvalid(f"judgment {path} is unreadable: {exc}") from exc
                # one vote per judgment file, so a duplicated id cannot outvote the other files
                mine = [
                    e["pass"]
                    for e in (data.get("items", []) if isinstance(data, dict) else [])
                    if isinstance(e, dict) and e.get("id") == rid and isinstance(e.get("pass"), bool)
                ]
                if mine:
                    votes.append(mine[0])
            if not votes:
                raise TaskInvalid(f"no judgment for rubric item {rid} in {run.name}/{fid}; re-run judge.py")
            seen_obs[rid] += 1
            repeated = repeated or len(votes) > 1
            unanimous[rid] += 1 if len(set(votes)) == 1 else 0
            run_hits[rid].append(1 if sum(votes) * 2 > len(votes) else 0)
    hits = {rid: sum(v) for rid, v in run_hits.items()}
    agreement = {rid: round(unanimous[rid] / seen_obs[rid], 4) for rid in hits} if repeated else None
    unstable = sorted(rid for rid, share in (agreement or {}).items() if share < AGREEMENT_MIN)
    stable = [rid for rid in hits if rid not in unstable]
    recall = round(sum(hits[r] for r in stable) / (runs * len(stable)), 4) if stable else None
    return {
        "rubric_hits": hits,
        "rubric_run_hits": run_hits,
        "rubric_agreement": agreement,
        "rubric_unstable": unstable,
        "rubric_recall": recall,
    }
