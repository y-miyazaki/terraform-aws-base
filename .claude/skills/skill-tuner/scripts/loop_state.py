#!/usr/bin/env python3
"""Mechanical part of the skill-tuner loop: snapshots, rounds, restore and the holdout finish.

  loop_state.py init     --target SKILL_DIR --state DIR
  loop_state.py baseline --state DIR RUN_OPTIONS
  loop_state.py round    --state DIR RUN_OPTIONS [--max-rounds N]
  loop_state.py finish   --state DIR RUN_OPTIONS

RUN_OPTIONS: --fixtures FILE --executor-cmd TEMPLATE [--model NAME] [--runs N] [--parallel N] [--timeout S]
(passed to run_arms.py). The agent edits only `DIR/trial/` between rounds; `DIR/snapshot/` is the
original and `DIR/kept/` the last kept state. `round` measures `trial` on the dev split, calls
`tally.py decide` against the kept metrics, then keeps the trial or restores it from `kept/`.
`finish` measures `snapshot` against `kept` once on the holdout split and copies `kept/` into the
target recorded by `init` only when that decision is `keep`. A run that fails twice makes a command exit 2 before any decision is recorded. `--runs` must be the same in every command. Each command prints one JSON line.

Exit status: 0 success, 2 invalid input or a failed step, 3 integrity violation (from tally.py).
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).parent
SKILL_FILES = ("SKILL.md", "references")


class Fail(Exception):
    def __init__(self, message: str, code: int = 2) -> None:
        super().__init__(message)
        self.code = code


def copy_skill(src: Path, dst: Path) -> None:
    """Replace dst with SKILL.md and references/ of src."""
    try:
        shutil.rmtree(dst, ignore_errors=True)
        dst.mkdir(parents=True)
        for name in SKILL_FILES:
            item = src / name
            if item.is_dir():
                shutil.copytree(item, dst / name)
            elif item.is_file():
                shutil.copy(item, dst / name)
    except (OSError, shutil.Error) as exc:
        raise Fail(f"cannot copy {src} to {dst}: {exc}") from exc


def size(skill: Path) -> int:
    return sum(f.stat().st_size for n in SKILL_FILES for f in ([skill / n] if (skill / n).is_file() else (skill / n).rglob("*")) if f.is_file())


def run(cmd: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


def measure(state: Path, name: str, skill: Path, split: str, opts: argparse.Namespace) -> Path:
    """Run one arm with run_arms.py and return its metrics file."""
    cmd = [sys.executable, str(HERE / "run_arms.py"), "--fixtures", opts.fixtures, "--split", split, "--work", str(state / "work"),
           "--arm", f"{name}={skill}", "--executor-cmd", opts.executor_cmd, "--model", opts.model, "--runs", str(opts.runs),
           "--parallel", str(opts.parallel), "--timeout", str(opts.timeout)]
    res = run(cmd)
    if res.returncode != 0:
        raise Fail(f"measuring {name} failed: {res.stderr.strip()[-400:]}")
    metrics = state / "work" / f"metrics_{name}.json"
    try:
        runs = json.loads(metrics.read_text(encoding="utf-8")).get("runs")
        shutil.copy(metrics, state / f"metrics_{name}_{split}.json")
    except (OSError, ValueError) as exc:
        raise Fail(f"run_arms wrote no usable metrics for {name}: {exc}") from exc
    if runs != opts.runs:
        raise Fail(f"{name}: {runs} of {opts.runs} runs finished (an executor run failed twice); re-run the command")
    return state / f"metrics_{name}_{split}.json"


def decide(state: Path, old: Path, new: Path, old_bytes: int, new_bytes: int, phase: str, rnd: int, max_rounds: int) -> dict:
    out = state / f"decision_{phase}_{rnd}.json"
    res = run([sys.executable, str(HERE / "tally.py"), "decide", "--old", str(old), "--new", str(new),
               "--old-bytes", str(old_bytes), "--new-bytes", str(new_bytes), "--phase", phase, "--round", str(rnd),
               "--ledger", str(state / "ledger.jsonl"), "--out", str(out)] + (["--max-rounds", str(max_rounds)] if max_rounds else []))
    if res.returncode != 0:
        raise Fail(f"decide failed: {res.stderr.strip()}", res.returncode)
    return json.loads(out.read_text(encoding="utf-8"))


def ledger_entries(state: Path) -> list:
    ledger = state / "ledger.jsonl"
    if not ledger.is_file():
        return []
    try:
        return [json.loads(line) for line in ledger.read_text(encoding="utf-8").splitlines() if line.strip()]
    except (OSError, ValueError) as exc:
        raise Fail(f"ledger {ledger} is unreadable: {exc}") from exc


def need_state(state: Path) -> None:
    if not all((state / d).is_dir() for d in ("snapshot", "kept", "trial")) or not (state / "target.txt").is_file():
        raise Fail(f"{state} is not an initialised state directory (run init first)")


def cmd_init(args: argparse.Namespace) -> dict:
    target, state = Path(args.target).resolve(), Path(args.state).resolve()
    if not (target / "SKILL.md").is_file():
        raise Fail(f"{target}/SKILL.md not found")
    if state.is_relative_to(target):
        raise Fail("--state must not be inside --target")
    if state.exists() and any(state.iterdir()):
        raise Fail(f"{state} already exists and is not empty")
    state.mkdir(parents=True, exist_ok=True)
    (state / "target.txt").write_text(str(target), encoding="utf-8")
    for name in ("snapshot", "kept", "trial"):
        copy_skill(target, state / name)
    return {"state": str(state), "bytes": size(state / "snapshot")}


def cmd_baseline(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    metrics = measure(state, "kept", state / "kept", "dev", args)
    return {"metrics": str(metrics), "bytes": size(state / "kept")}


def cmd_round(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    old = state / "metrics_kept_dev.json"
    if not old.is_file():
        raise Fail("no baseline metrics; run baseline first")
    dev = [e for e in ledger_entries(state) if e.get("phase") == "dev"]
    if dev and dev[-1].get("decision") == "stop":
        raise Fail("the loop already stopped; run finish", 2)
    rnd = len(dev) + 1
    new = measure(state, "trial", state / "trial", "dev", args)
    decision = decide(state, old, new, size(state / "kept"), size(state / "trial"), "dev", rnd, args.max_rounds)
    if decision["decision"] == "keep":
        copy_skill(state / "trial", state / "kept")
        shutil.copy(new, old)
    else:
        copy_skill(state / "kept", state / "trial")
    return {"round": rnd, **decision}


def cmd_finish(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    if any(e.get("phase") == "holdout" for e in ledger_entries(state)):
        raise Fail("holdout was already used for this state", 3)
    target = Path((state / "target.txt").read_text(encoding="utf-8"))
    if not (target / "SKILL.md").is_file():
        raise Fail(f"recorded target {target} has no SKILL.md")
    original = measure(state, "original", state / "snapshot", "holdout", args)
    final = measure(state, "final", state / "kept", "holdout", args)
    decision = decide(state, original, final, size(state / "snapshot"), size(state / "kept"), "holdout", 1, 0)
    applied = decision["decision"] == "keep"
    if applied:
        try:
            for name in SKILL_FILES:
                dst = target / name
                if dst.is_dir():
                    shutil.rmtree(dst)
                elif dst.is_file():
                    dst.unlink()
            for name in SKILL_FILES:
                src = state / "kept" / name
                if src.is_dir():
                    shutil.copytree(src, target / name)
                elif src.is_file():
                    shutil.copy(src, target / name)
        except (OSError, shutil.Error) as exc:
            raise Fail(f"holdout decision recorded but writing {target} failed ({exc}); restore it from {state}/kept") from exc
    return {**decision, "applied": applied}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    def add(name: str, run_opts: bool, target: bool = False, rounds: bool = False) -> argparse.ArgumentParser:
        p = sub.add_parser(name)
        p.add_argument("--state", required=True)
        if target:
            p.add_argument("--target", required=True)
        if run_opts:
            p.add_argument("--fixtures", required=True)
            p.add_argument("--executor-cmd", required=True)
            p.add_argument("--model", default="")
            p.add_argument("--runs", type=int, default=5)
            p.add_argument("--parallel", type=int, default=8)
            p.add_argument("--timeout", type=int, default=900)
        if rounds:
            p.add_argument("--max-rounds", type=int, default=0, help="0 keeps the tally.py default")
        return p

    add("init", False, target=True)
    add("baseline", True)
    add("round", True, rounds=True)
    add("finish", True)
    args = ap.parse_args()
    try:
        result = {"init": cmd_init, "baseline": cmd_baseline, "round": cmd_round, "finish": cmd_finish}[args.cmd](args)
    except Fail as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return exc.code
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
