#!/usr/bin/env python3
"""Mechanical part of the skill-tuner loop: snapshots, rounds, restores and the holdout finish.

  loop_state.py init     --target SKILL_DIR --state DIR
  loop_state.py baseline --state DIR RUN_OPTIONS
  loop_state.py round    --state DIR RUN_OPTIONS [--max-rounds N]
  loop_state.py finish   --state DIR RUN_OPTIONS --runs N
  loop_state.py report   --state DIR [--max-fixtures N]

RUN_OPTIONS: --fixtures FILE --executor-cmd TEMPLATE [--model NAME] [--runs N] [--max-launches N] [--max-fixtures N]
[--parallel N] [--timeout S] [--judge-cmd TEMPLATE --judge-model NAME] [--judge-repeats N] (passed to run_arms.py and,
for --max-fixtures, also to tally.py; the judge options
are required when the fixtures have rubric items, and the judge model must differ from --model). The agent edits
only `DIR/trial/` between rounds; `DIR/snapshot/` is the original and `DIR/kept/` the last kept state. `round`
measures `trial` on the dev split, calls `tally.py decide` against the kept metrics, then keeps the trial or restores
it from `kept/`. `finish` measures `snapshot` against `kept` once on the holdout split and copies `kept/` into the
target recorded by `init` only when that decision is `keep`; when the ledger has no `keep` round, `finish` launches
nothing, leaves the holdout unused and the target unchanged, and prints `"decision": "not run"` (exit 0), whatever its budget (only `--max-launches 0` still prints the estimate). `baseline` and `finish` also measure the `bare` arm
(no skill), which only labels the result and never moves keep/revert; `finish` writes `DIR/verdict_holdout.md` and
`report` writes `DIR/verdict_dev.md` (bare / original / final table and verdict line from `tally.py verdict`,
plus one line per round from its `decision_dev_<N>.json`: the trial's fixture score delta against the kept skill,
the items it gained and lost, and the reasons, because after a revert final equals original; no executor runs). Before anything runs, `baseline` (2 arms on dev), `round` (1 arm on dev) and `finish` (3 arms on
the holdout) count their executor and judge launches and refuse (exit 2) when the count is above `--max-launches`
(default `MAX_LAUNCHES` of tally.py), `--judge-repeats` is below 1 or the split has fewer items than tally.py's
`MIN_ITEMS` or more fixtures than `--max-fixtures` (default `MAX_FIXTURES`); the JSON output carries `launches`.
`--max-launches 0` asks only for the count: every measuring command, also `round` before a baseline exists, prints
`launches: N (estimate; ...)` to stderr and exits 2 without running anything. Failed runs are retried only with what `--max-launches` leaves
above that count, shared by all arms of the command, so a command never starts more launches than the budget. A run
still missing makes a command exit 2 before any decision is recorded, naming the run and whether it was retried;
re-run it.
Before its first holdout run, `finish` records `snapshot/` and `kept/` in `DIR/holdout_started.json`: from then on
`baseline` and `round` refuse (exit 2), and a re-run `finish` (after a failed run) continues only on the same copies
(exit 3 otherwise, also when that file is unreadable). `finish` writes `verdict_holdout.md` only after the
holdout decision is recorded and before it applies the kept skill, so a failed apply still leaves it. `--runs` and `--judge-repeats` must be the same in every command. Each command prints one JSON line.

Exit status: 0 success, 2 invalid input, a failed step or a precondition to meet first, 3 integrity violation
(never retried).
"""

from __future__ import annotations

import argparse
import filecmp
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import tally  # owns the minimums, the launch budget and the ledger format

HERE = Path(__file__).parent
# Only these are edited and written back to the target; the rest of the skill directory is measured as it is.
SKILL_FILES = ("SKILL.md", "references")


class Fail(Exception):
    def __init__(self, message: str, code: int = 2) -> None:
        super().__init__(message)
        self.code = code


def copy_skill(src: Path, dst: Path, ignore: tuple[str, ...] = ()) -> None:
    """Replace dst with the whole skill directory src, minus tally.skill_ignore(ignore)."""
    try:
        shutil.rmtree(dst, ignore_errors=True)
        shutil.copytree(src, dst, ignore=tally.skill_ignore(ignore))
    except (OSError, shutil.Error) as exc:
        raise Fail(f"cannot copy {src} to {dst}: {exc}") from exc


def state_ignore(state: Path) -> tuple[str, ...]:
    """Ignore patterns recorded by init (one per line)."""
    path = state / "skill_ignore.txt"
    return tuple(path.read_text(encoding="utf-8").splitlines()) if path.is_file() else ()


def skill_files(skill: Path) -> list[Path]:
    """Sorted relative paths of the files of a state copy (state/<name>/) that skill_ignore keeps."""
    rule, found = tally.skill_ignore(state_ignore(skill.parent)), []
    for root, dirs, names in os.walk(skill):
        dropped = rule(root, dirs + names)
        dirs[:] = [d for d in dirs if d not in dropped]
        found += [(Path(root) / n).relative_to(skill) for n in names if n not in dropped]
    return sorted(found)


def files(skill: Path, editable: bool) -> set[Path]:
    """Relative file paths of a skill copy: the editable ones (SKILL.md, references/) or all the others."""
    return {f for f in skill_files(skill) if (f.parts[0] in SKILL_FILES) == editable}


def check_untouched(skill: Path, snapshot: Path) -> None:
    """Fail when a copy differs from the snapshot outside SKILL.md and references/ (that part is measured but never written back)."""
    others = files(skill, False)
    if others != files(snapshot, False) or any(not filecmp.cmp(skill / f, snapshot / f, shallow=False) for f in others):
        raise Fail(f"{skill} differs from the snapshot outside SKILL.md and references/; only those are edited and written back")


def size(skill: Path) -> int:
    return sum(
        f.stat().st_size
        for n in SKILL_FILES
        for f in ([skill / n] if (skill / n).is_file() else (skill / n).rglob("*"))
        if f.is_file()
    )


def run(cmd: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


def measure(state: Path, name: str, skill: Path | None, split: str, opts: argparse.Namespace) -> Path:
    """Run one arm with run_arms.py and return its metrics file; skill None runs the bare arm (no skill)."""
    try:  # this arm's own launches plus what the command budget still has for retries
        budget = tally.launches(opts.fixtures, split, 1, opts.runs, opts.judge_repeats) + opts.room
    except tally.InvalidInput as exc:
        raise Fail(str(exc)) from exc
    cmd = [
        sys.executable,
        str(HERE / "run_arms.py"),
        "--fixtures",
        opts.fixtures,
        "--split",
        split,
        "--work",
        str(state / "work"),
        "--arm",
        name if skill is None else f"{name}={skill}",
        "--executor-cmd",
        opts.executor_cmd,
        "--model",
        opts.model,
        "--runs",
        str(opts.runs),
        "--max-launches",
        str(budget),
        "--max-fixtures",
        str(opts.max_fixtures),
        "--parallel",
        str(opts.parallel),
        "--timeout",
        str(opts.timeout),
    ]
    if opts.judge_cmd:
        judge = ["--judge-cmd", opts.judge_cmd, "--judge-model", opts.judge_model]
        cmd += [*judge, "--judge-repeats", str(opts.judge_repeats)]
    res = run(cmd)
    if res.returncode != 0:
        raise Fail(f"measuring {name} failed: {res.stderr.strip()[-400:]}")
    try:
        opts.room -= json.loads(res.stdout.strip().splitlines()[-1])["retries"]
    except (IndexError, ValueError, KeyError, TypeError) as exc:
        raise Fail(f"run_arms printed no usable summary for {name}: {exc!r}") from exc
    metrics = state / "work" / f"metrics_{name}.json"
    try:
        runs = json.loads(metrics.read_text(encoding="utf-8")).get("runs")
        shutil.copy(metrics, state / f"metrics_{name}_{split}.json")
    except (OSError, ValueError) as exc:
        raise Fail(f"run_arms wrote no usable metrics for {name}: {exc}") from exc
    if runs != opts.runs:
        dropped = "; ".join(line.removeprefix("WARN: ") for line in res.stderr.splitlines() if " dropped, " in line)
        dropped = dropped or res.stderr.strip()[-400:] or "run_arms gave no reason"  # quote run_arms when no line names it
        raise Fail(f"{name}: {runs} of {opts.runs} runs finished ({dropped}); re-run the command")
    return state / f"metrics_{name}_{split}.json"


def decide(state: Path, old: Path, new: Path, sizes: tuple, phase: str, rnd: int, max_rounds: int, max_fixtures: int) -> dict:
    out = state / f"decision_{phase}_{rnd}.json"
    res = run(
        [
            sys.executable,
            str(HERE / "tally.py"),
            "decide",
            "--old",
            str(old),
            "--new",
            str(new),
            "--old-bytes",
            str(sizes[0]),
            "--new-bytes",
            str(sizes[1]),
            "--max-fixtures",
            str(max_fixtures),
            "--phase",
            phase,
            "--round",
            str(rnd),
            "--ledger",
            str(state / "ledger.jsonl"),
            "--out",
            str(out),
        ]
        + (["--max-rounds", str(max_rounds)] if max_rounds else [])
    )
    if res.returncode != 0:
        raise Fail(f"decide failed: {res.stderr.strip()}", res.returncode)
    return json.loads(out.read_text(encoding="utf-8"))


def tree_digest(skill: Path | None) -> str | None:
    """sha256 over the relative paths and bytes of the files of a state copy (None for the bare arm)."""
    if skill is None:
        return None
    h = hashlib.sha256()
    for rel in skill_files(skill):
        h.update(str(rel).encode() + b"\0" + (skill / rel).read_bytes())
    return h.hexdigest()


def bind(path: Path, skills: tuple, check: bool) -> None:
    """Record the digests of the compared skill copies in path, or (check) stop with exit 3 when they differ from the
    recorded ones: a started holdout resumes only on the skills it began with."""
    bound = [tree_digest(s) for s in skills]
    if not check:
        try:
            path.write_text(json.dumps(bound), encoding="utf-8")
        except OSError as exc:
            raise Fail(f"cannot write {path}: {exc.strerror}") from exc
        return
    try:
        recorded = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        recorded = None
    if recorded != bound:
        names = " or ".join(str(s) for s in skills if s is not None)
        raise Fail(f"{names} changed since {path.name} was recorded (or it is missing or unreadable)", 3)


def verdict(state: Path, split: str, final: Path, max_fixtures: int) -> dict:
    """Write state/verdict_<split>.md with tally.py verdict (bare / original / final) and return its path and last line."""
    out = state / f"verdict_{split}.md"
    original = state / ("metrics_original_dev.json" if split == "dev" else "metrics_original_holdout.json")
    res = run(
        [
            sys.executable,
            str(HERE / "tally.py"),
            "verdict",
            "--bare",
            str(state / f"metrics_bare_{split}.json"),
            "--original",
            str(original),
            "--final",
            str(final),
            "--original-bytes",
            str(size(state / "snapshot")),
            "--final-bytes",
            str(size(state / "kept")),
            "--split",
            split,
            "--max-fixtures",
            str(max_fixtures),
            "--out",
            str(out),
        ]
    )
    if res.returncode != 0:
        raise Fail(f"verdict failed: {res.stderr.strip()}", res.returncode)
    return {"verdict": str(out), "line": out.read_text(encoding="utf-8").splitlines()[-1]}


def read_ledger(state: Path) -> list:
    try:
        return tally.read_ledger(str(state / "ledger.jsonl"))
    except tally.InvalidInput as exc:
        raise Fail(str(exc)) from exc


def holdout_closed(state: Path) -> None:
    """Refuse further tuning once finish has started to measure the holdout."""
    if (state / "holdout_started.json").exists():
        raise Fail("finish has started on the holdout, so the loop is over; re-run finish if it has not decided yet")


def check_plan(args: argparse.Namespace, split: str, arms: int, *also: str) -> int:
    """Refuse (exit 2) before any run a measurement below the minimum items, or above the launch budget; return the
    number of executor and judge launches of measuring `arms` arms on `split`, and leave the rest of the budget, which
    the arms' retries share, in args.room."""
    try:
        for name in (split, *also):
            tally.check_plan(args.fixtures, name, args.runs, args.max_fixtures)
        count = tally.launches(args.fixtures, split, arms, args.runs, args.judge_repeats)
        tally.check_launches(count, args.max_launches)
    except tally.Estimate:
        raise
    except tally.InvalidInput as exc:
        raise Fail(str(exc)) from exc
    args.room = args.max_launches - count
    return count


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
    ignore = tuple(args.skill_ignore)
    (state / "skill_ignore.txt").write_text("\n".join(ignore), encoding="utf-8")
    for name in ("snapshot", "kept", "trial"):
        copy_skill(target, state / name, ignore)
    return {"state": str(state), "bytes": size(state / "snapshot")}


def cmd_baseline(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    holdout_closed(state)
    launches = check_plan(args, "dev", 2, "holdout")
    measure(state, "bare", None, "dev", args)
    metrics = measure(state, "kept", state / "kept", "dev", args)
    original = state / "metrics_original_dev.json"
    if not original.is_file():  # round overwrites the kept metrics on keep; a later baseline measures the kept skill
        shutil.copy(metrics, original)
    return {"metrics": str(metrics), "bytes": size(state / "kept"), "launches": launches}


def cmd_report(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    if not all((state / f"metrics_{n}_dev.json").is_file() for n in ("bare", "original", "kept")):
        raise Fail("no baseline metrics; run baseline first")
    result = verdict(state, "dev", state / "metrics_kept_dev.json", args.max_fixtures)
    # after a revert final equals original, so each trial's own effect is shown from its decision file
    rounds = round_lines(state)
    if rounds:
        out = Path(result["verdict"])
        lines = out.read_text(encoding="utf-8").splitlines()
        out.write_text(
            "\n".join([*lines[:-1], "Rounds (each trial against the kept skill):", *rounds, "", lines[-1]]) + "\n",
            encoding="utf-8",
        )
    return {**result, "rounds": rounds}


def round_line(path: Path) -> str:
    """One report line from a decision file: decision, fixture score delta, items gained and lost, reasons."""
    try:
        d = json.loads(path.read_text(encoding="utf-8"))
        e = d.get("effect") or {}  # absent in decision files of older versions: decision and reasons only
        parts = [str(d.get("decision", "?"))]
        if e:
            parts += [
                f"fixture score {e['fixture_score']:+.2f}",
                f"negative findings {e['negative_findings']:+d}",
                "gained " + (", ".join(e["gained"]) or "none"),
                "lost " + (", ".join(e["lost"]) or "none"),
            ]
        return f"- round {d.get('round', path.stem)}: " + "; ".join(parts + [str(r) for r in d.get("reasons", [])])
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        raise Fail(
            f"cannot read {path.name}: {exc!r}; fix or remove that file (the ledger keeps the decision) and re-run report"
        ) from exc


def round_lines(state: Path) -> list[str]:
    """One line per dev round, in round order."""
    paths = [p for p in state.glob("decision_dev_*.json") if p.stem.rsplit("_", 1)[1].isdigit()]
    return [round_line(p) for p in sorted(paths, key=lambda p: int(p.stem.rsplit("_", 1)[1]))]


def cmd_round(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    launches = check_plan(args, "dev", 1)  # first, so --max-launches 0 gives the count before a baseline exists
    old = state / "metrics_kept_dev.json"
    if not old.is_file():
        raise Fail("no baseline metrics; run baseline first")
    holdout_closed(state)
    dev = [e for e in read_ledger(state) if e.get("phase") == "dev"]
    if dev and dev[-1].get("decision") == "stop":
        raise Fail("the loop already stopped; run finish", 2)
    rnd = len(dev) + 1
    check_untouched(state / "trial", state / "snapshot")
    new = measure(state, "trial", state / "trial", "dev", args)
    sizes = (size(state / "kept"), size(state / "trial"))
    decision = decide(state, old, new, sizes, "dev", rnd, args.max_rounds, args.max_fixtures)
    if decision["decision"] == "keep":
        copy_skill(state / "trial", state / "kept", state_ignore(state))
        shutil.copy(new, old)
    else:
        copy_skill(state / "kept", state / "trial", state_ignore(state))
    return {"round": rnd, **decision, "launches": launches}


def cmd_finish(args: argparse.Namespace) -> dict:
    state = Path(args.state)
    need_state(state)
    if args.runs is None:  # finish can overwrite the target skill, so its run count is never a silent default
        raise Fail("finish needs an explicit --runs (the same value baseline and round used); it has no default")
    if any(e.get("phase") == "holdout" for e in read_ledger(state)):  # checked before any run
        raise Fail("holdout was already used for this state", 3)
    kept = any(e.get("phase") == "dev" and e.get("decision") == "keep" for e in read_ledger(state))
    if not kept and args.max_launches != 0:  # before the plan check: a finish that launches nothing needs no budget
        # kept/ equals the original: a holdout run could only measure noise, and it would use up the holdout
        return {
            "decision": "not run",
            "applied": False,
            "launches": 0,
            "reason": "no round was kept, so the holdout was not run and stays unused; the target is unchanged",
        }
    launches = check_plan(args, "holdout", 3)  # --max-launches 0 still gives the estimate without a kept round
    target = Path((state / "target.txt").read_text(encoding="utf-8"))
    if not (target / "SKILL.md").is_file():
        raise Fail(f"recorded target {target} has no SKILL.md")
    check_untouched(state / "kept", state / "snapshot")
    started = state / "holdout_started.json"
    # the holdout is looked at once: a resumed finish measures only the snapshot and kept/ it started with
    bind(started, (state / "snapshot", state / "kept"), started.exists())
    measure(state, "bare", None, "holdout", args)
    original = measure(state, "original", state / "snapshot", "holdout", args)
    final = measure(state, "final", state / "kept", "holdout", args)
    verdict(
        state, "holdout", final, args.max_fixtures
    )  # a verdict that cannot be written must fail before decide uses the holdout
    (state / "verdict_holdout.md").unlink(missing_ok=True)  # rewritten after the decision, so no verdict exists without one
    sizes = (size(state / "snapshot"), size(state / "kept"))
    decision = decide(state, original, final, sizes, "holdout", 1, 0, args.max_fixtures)
    applied = decision["decision"] == "keep"
    try:  # before the apply step, so a failed apply (which cannot be re-run) still leaves the verdict
        decision.update(verdict(state, "holdout", final, args.max_fixtures))
    except Fail as exc:
        raise Fail(
            f"holdout decision recorded ({decision['decision']}, not applied) but writing the verdict failed: {exc}"
        ) from exc
    if applied:
        try:
            for rel in files(state / "snapshot", True) - files(state / "kept", True):
                (target / rel).unlink(missing_ok=True)
            for name in SKILL_FILES:
                src = state / "kept" / name
                if src.is_dir():
                    shutil.copytree(src, target / name, dirs_exist_ok=True)
                elif src.is_file():
                    shutil.copy(src, target / name)
        except (OSError, shutil.Error) as exc:
            raise Fail(f"holdout decision recorded but writing {target} failed ({exc}); restore it from {state}/kept") from exc
    return {**decision, "applied": applied, "launches": launches}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    def add(name: str, run_opts: bool, target: bool = False, rounds: bool = False) -> argparse.ArgumentParser:
        p = sub.add_parser(name)
        p.add_argument("--state", required=True)
        if target:
            p.add_argument("--target", required=True)
            p.add_argument(
                "--skill-ignore",
                action="append",
                default=[],
                metavar="PATTERN",
                help="file or directory name pattern (fnmatch, any depth) left out of the skill copies, e.g. scripts or *.png",
            )
        if run_opts or name == "report":
            p.add_argument("--max-fixtures", type=int, default=tally.MAX_FIXTURES)
        if run_opts:
            p.add_argument("--max-launches", type=int, default=tally.MAX_LAUNCHES)
            p.add_argument("--fixtures", required=True)
            p.add_argument("--executor-cmd", required=True)
            p.add_argument("--model", default="")
            p.add_argument("--runs", type=int, default=None if name == "finish" else tally.DEFAULT_RUNS)
            p.add_argument("--parallel", type=int, default=8)
            p.add_argument("--timeout", type=int, default=900)
            p.add_argument("--judge-cmd", default="")
            p.add_argument("--judge-model", default="")
            p.add_argument("--judge-repeats", type=int, default=tally.DEFAULT_JUDGE_REPEATS)
        if rounds:
            p.add_argument("--max-rounds", type=int, default=0, help="0 keeps the tally.py default")
        return p

    add("init", False, target=True)
    add("baseline", True)
    add("round", True, rounds=True)
    add("finish", True)
    add("report", False)
    args = ap.parse_args()
    try:
        result = {"init": cmd_init, "baseline": cmd_baseline, "round": cmd_round, "finish": cmd_finish, "report": cmd_report}[
            args.cmd
        ](args)
    except tally.Estimate as exc:
        print(exc, file=sys.stderr)
        return 2
    except Fail as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return exc.code
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
