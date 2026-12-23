#!/usr/bin/env python3
"""Judge rubric items of task-fixture runs with a model that is not the executor's.

  judge.py --fixtures FILE --split dev|holdout --task-runs DIR --out DIR
           --judge-cmd TEMPLATE --judge-model NAME --executor-model NAME
           [--repeats N] [--max-retries N] [--parallel 8] [--timeout 900]

For every run directory `r<N>/` under --task-runs, one judge call covers every task fixture that has rubric items:
per fixture, separated in the prompt, it sees the task prompt, the executor's final answer, the tail of its
transcript and the files it left, never the arm name, and it answers each rubric item with pass true or false. The
call is repeated --repeats times (default `DEFAULT_JUDGE_REPEATS` of tally.py, one); tally.py takes the majority and,
with more than one repeat, reports how often those repeats agreed. The call writes `DIR/r<N>/+all.j<K>.json` (`+` starts no fixture id, so it never meets a fixture's file); a
complete verdict is split into `DIR/r<N>/<fixture>.j<K>.json` ({"items": [{"id": ..., "pass": true}]}) for tally.py
and removed.
One failed call loses every rubric verdict of its run and repeat. Prints one JSON summary line.

The judge model must be named and must differ from the executor model: a model grades its own output
too kindly. TEMPLATE is a command line split like a shell would (no shell is run); tokens may use
{prompt} {model} {work} {out} {out_dir}. The CLI must start a fresh context, read nothing else and write
the verdict JSON to {out}. A verdict file that is missing, malformed or lacks an item id is requested once more, at most
--max-retries times over all jobs (no limit when omitted; run_arms.py passes what its launch budget leaves); the
summary line reports the retries used.

Exit status: 0 success, 2 invalid input or usage.
"""

from __future__ import annotations

import argparse
import json
import shlex
import subprocess
import sys
import threading
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import tally
import tasks as task_fixtures

PLACEHOLDERS = ("prompt", "model", "work", "out", "out_dir")
EXCERPT_CHARS = 12000
LISTED_FILES = 50

PROMPT = (
    "You grade one run of an AI assistant on {count} task(s), each against its own rubric. Judge each task only on "
    "its own evidence below; do not read anything else. Mark an item pass=true only when the evidence clearly "
    "satisfies it, otherwise false.\n\n{sections}"
    'Write ONLY a JSON file to {out} with this shape: {{"items":[{{"id":"<rubric id>","pass":true}}]}} '
    "with one entry for every rubric id of every task. Then reply with just: done"
)
SECTION = (
    "===== TASK {fid} =====\n"
    "TASK GIVEN TO THE ASSISTANT:\n{task}\n\n"
    "FINAL ANSWER OF THE ASSISTANT:\n{answer}\n\n"
    "END OF TRANSCRIPT (tool calls and replies, last {limit} characters):\n{transcript}\n\n"
    "FILES LEFT IN THE ASSISTANT'S WORK COPY:\n{files}\n\n"
    "RUBRIC OF TASK {fid}:\n{rubric}\n\n"
)


class UsageError(Exception):
    """Invalid input or usage (exit 2)."""


def check_template(template: list[str]) -> None:
    probe = {k: f"<{k}>" for k in PLACEHOLDERS}
    try:
        rendered = [t.format_map(probe) for t in template]
    except (KeyError, ValueError, IndexError, AttributeError, TypeError) as exc:
        raise UsageError(
            f"--judge-cmd: unusable placeholder or brace ({exc!r}); known: {', '.join('{' + k + '}' for k in PLACEHOLDERS)}"
        ) from exc
    if not any("<prompt>" in t for t in rendered):
        raise UsageError("--judge-cmd must pass {prompt} to the judge")
    if not any("<model>" in t for t in rendered):
        raise UsageError("--judge-cmd must pass {model}, or the judge/executor model separation cannot be checked")


def tail(text: str) -> str:
    return text[-EXCERPT_CHARS:] if text else "(empty)"


def list_files(workdir: Path) -> str:
    if not workdir.is_dir():
        return "(none)"
    names = sorted(str(p.relative_to(workdir)) for p in workdir.rglob("*") if p.is_file())
    shown = names[:LISTED_FILES] + ([f"... and {len(names) - LISTED_FILES} more"] if len(names) > LISTED_FILES else [])
    return "\n".join(shown) or "(none)"


def read_verdict(path: Path, ids: list) -> dict | None:
    """{id: pass} for every id, or None when the file is missing, malformed or lacks an id."""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    items = data.get("items") if isinstance(data, dict) else None
    if not isinstance(items, list):
        return None
    got = {e.get("id"): e.get("pass") for e in items if isinstance(e, dict)}
    return {i: got[i] for i in ids} if all(isinstance(got.get(i), bool) for i in ids) else None


class Retries:
    """Retries shared by all judge jobs: at most `limit` in total (None: one per job)."""

    def __init__(self, limit: int | None) -> None:
        self.limit, self.used, self.lock = limit, 0, threading.Lock()

    def take(self) -> bool:
        with self.lock:
            if self.limit is not None and self.used >= self.limit:
                return False
            self.used += 1
            return True


def judge_one(args: argparse.Namespace, out_dir: Path, tasks: dict, run: Path, k: int, retries: Retries) -> bool:
    """One call judging every rubric fixture of a run; a complete verdict is split into one file per fixture."""
    out = out_dir / run.name / f"+all.j{k}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    ids = [r["id"] for t in tasks.values() for r in t["rubric"]]
    sections = "".join(
        SECTION.format(
            fid=fid,
            task=task["prompt"],
            answer=tail(task_fixtures.read_text(run / f"{fid}.answer.txt")),
            limit=EXCERPT_CHARS,
            transcript=tail(task_fixtures.read_text(run / f"{fid}.transcript.txt")),
            files=list_files(run / fid),
            rubric="\n".join(f"- {r['id']}: {r['text']}" for r in task["rubric"]),
        )
        for fid, task in tasks.items()
    )
    prompt = PROMPT.format(count=len(tasks), sections=sections, out=out)
    values = {"prompt": prompt, "model": args.judge_model, "work": str(out_dir), "out": str(out), "out_dir": str(out.parent)}
    cmd = [t.format_map(values) for t in args.judge_cmd]
    for attempt in (1, 2):
        if attempt == 2 and not retries.take():
            break
        out.unlink(missing_ok=True)
        try:
            res = subprocess.run(
                cmd, cwd=out_dir, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=args.timeout, check=False
            )
            if res.returncode != 0 and not out.is_file():
                print(
                    f"WARN: judge {run.name}/+all.j{k} attempt {attempt}: exited {res.returncode}: {res.stderr.strip()[:200]}",
                    file=sys.stderr,
                )
        except (OSError, subprocess.TimeoutExpired) as exc:
            print(f"WARN: judge {run.name}/+all.j{k} attempt {attempt}: {exc}", file=sys.stderr)
        verdict = read_verdict(out, ids)
        if verdict is not None:
            for fid, task in tasks.items():
                items = [{"id": r["id"], "pass": verdict[r["id"]]} for r in task["rubric"]]
                (out.parent / f"{fid}.j{k}.json").write_text(json.dumps({"items": items}), encoding="utf-8")
            out.unlink()
            return True
    out.unlink(missing_ok=True)
    return False


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fixtures", required=True)
    ap.add_argument("--split", required=True, choices=["dev", "holdout"])
    ap.add_argument("--task-runs", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--judge-cmd", required=True, type=shlex.split)
    ap.add_argument("--judge-model", required=True)
    ap.add_argument("--executor-model", required=True)
    ap.add_argument("--repeats", type=int, default=tally.DEFAULT_JUDGE_REPEATS)
    ap.add_argument("--max-retries", type=int, default=None)
    ap.add_argument("--parallel", type=int, default=8)
    ap.add_argument("--timeout", type=int, default=900)
    args = ap.parse_args()
    try:
        if not args.judge_model.strip() or not args.executor_model.strip():
            raise UsageError("--judge-model and --executor-model must be named")
        if args.judge_model.strip().casefold() == args.executor_model.strip().casefold():
            raise UsageError("the judge model must differ from the executor model")
        if args.repeats < 1 or args.parallel < 1 or args.timeout < 1:
            raise UsageError("--repeats, --parallel and --timeout must be positive")
        if args.max_retries is not None and args.max_retries < 0:
            raise UsageError("--max-retries must not be negative")
        check_template(args.judge_cmd)
        tasks = {fid: t for fid, t in task_fixtures.parse_tasks(args.fixtures, args.split, set()).items() if t["rubric"]}
        runs = task_fixtures.run_dirs(args.task_runs)
    except (UsageError, task_fixtures.TaskInvalid) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2
    if not tasks:
        print(json.dumps({"judgments": 0, "missing": 0, "retries": 0}))
        return 0
    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    for run in runs:  # verdicts of an earlier call (any repeat count) must not be scored as votes of this one
        for fid in tasks:
            for stale in (out_dir / run.name).glob(f"{fid}.j*.json"):
                stale.unlink()
    jobs = [(run, k) for run in runs for k in range(1, args.repeats + 1)]
    retries = Retries(args.max_retries)
    with ThreadPoolExecutor(max_workers=args.parallel) as pool:
        done = list(pool.map(lambda j: judge_one(args, out_dir, tasks, j[0], j[1], retries), jobs))
    summary = {"judgments": sum(done), "missing": len(done) - sum(done), "retries": retries.used}
    print(json.dumps({**summary, "repeats": args.repeats, "judge_model": args.judge_model}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
