#!/usr/bin/env python3
"""Run fresh-context executors for each arm on one fixture split, then score each arm.

  run_arms.py --fixtures FILE --split dev|holdout --work DIR
              --arm bare --arm NAME=SKILL_DIR ... --executor-cmd TEMPLATE [--model NAME]
              [--runs N] [--max-launches N] [--max-fixtures N] [--parallel 8] [--timeout 900]
              [--judge-cmd TEMPLATE --judge-model NAME [--judge-repeats N]]  (repeats: DEFAULT_JUDGE_REPEATS)

`--runs` defaults to `DEFAULT_RUNS` of tally.py (one pass). Before any launch it counts the executor and judge
launches (tally.py `launches`) and exits 2 when they exceed `--max-launches` (default `MAX_LAUNCHES` of tally.py) or
`--judge-repeats` is below 1, or when the split has more fixtures than `--max-fixtures` (default `MAX_FIXTURES`). Retries spend only what `--max-launches` leaves above that count, so the launches of
a call, retries included, never exceed it; the summary reports the count as `launches` and the retries as `retries`.
An arm is `bare` (no skill) or `NAME=SKILL_DIR` (a directory holding SKILL.md and references/).
Writes `DIR/metrics_<arm>.json` per arm (tally.py score output) and prints one JSON summary line.
TEMPLATE is the executor command line (split like a shell would, no shell is run). Each token may use
{prompt} {model} {work} {fx} {out} {out_dir} {skill_dir}; {skill_dir} is the arm's skill copy, or the
fixtures directory for `bare`. The executor must run in a fresh context, read the fixtures, and write
the findings JSON to {out}; where the prompt cannot reach, grant access to {fx}, {out_dir} and {skill_dir}.
A run whose findings file is missing is run once more while the budget has room; runs still missing are
scored without it, reported under `missing`, and named in a WARN line that says whether they were retried. The
retry room is shared round-robin over the arms; when the arms still finish different run counts, it exits 2.

Seeded-defect fixtures (`kind` seeded or negative) are run once per arm and run with one review prompt.
Task fixtures (`kind` task, see tasks.py) are run once per arm, run and fixture with the fixture's own
prompt: {fx} is the run's work copy of the fixture inputs, {out} the file for the final answer, {out_dir}
the run directory, and the executor's stdout and stderr become the transcript. Rubric items of task
fixtures are judged by judge.py; that needs --judge-cmd, --judge-model and a named --model that differs.

Exit status: 0 success, 2 invalid input or usage.
"""

from __future__ import annotations

import argparse
import json
import shlex
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import tally
import tasks as task_fixtures

TALLY = Path(__file__).with_name("tally.py")
JUDGE = Path(__file__).with_name("judge.py")
TASK_BARE_SENTENCE = "Use your own judgment."
TASK_SKILL_SENTENCE = (
    "Before starting, read {skill}/SKILL.md and follow the procedure it describes, "
    "loading the reference files it tells you to read."
)
TASK_PROMPT = (
    "{task}\n\n{arm_sentence} Work only inside this directory, and do not read anything outside the paths "
    "named in this prompt:\n{fx}\nWhen done, write your final answer (the report or reply you would give "
    "the user) as plain text to this file:\n{out}\nThen reply with just: done"
)
BARE_SENTENCE = "Use your own judgment as a senior reviewer."
SKILL_SENTENCE = (
    "Before reviewing, read {skill}/SKILL.md and follow the review procedure it describes, "
    "loading the reference files it tells you to read. "
    "The skill's own report format is replaced by the JSON file requested below."
)
PROMPT = (
    "Code review task. Review the source files under {fx} (one directory per fixture, each file is "
    "self-contained). {arm_sentence} Do not read anything outside the paths named in this prompt. "
    "When done, write ONLY a JSON file to {out} with this shape: "
    '{{"findings":[{{"fixture":"<dir name>","file":"<file name>","line":123,'
    '"snippet":"<the verbatim code line the finding concerns>","summary":"one sentence"}}]}} '
    "where line is the line number in that file. Number lines from 1 within each file on its own, "
    "never across files. List every issue you consider worth reporting across all fixtures; "
    "a fixture with no findings is allowed. Then reply with just: done"
)


class UsageError(Exception):
    """Invalid input or usage (exit 2)."""


def valid_name(name: str) -> bool:
    return bool(name) and name.replace("_", "").replace("-", "").isalnum()


PLACEHOLDERS = ("prompt", "model", "work", "fx", "out", "out_dir", "skill_dir")


def check_template(template: list[str], name: str = "--executor-cmd", need_model: bool = False) -> None:
    """Reject a template that cannot be filled or would not pass the prompt (a literal brace needs `{{`/`}}`)."""
    probe = {k: f"<{k}>" for k in PLACEHOLDERS}
    try:
        rendered = [t.format_map(probe) for t in template]
    except (KeyError, ValueError, IndexError, AttributeError, TypeError) as exc:
        raise UsageError(
            f"{name}: unusable placeholder or brace ({exc!r}); known: "
            f"{', '.join('{' + k + '}' for k in PLACEHOLDERS)}; write a literal brace as {{{{ or }}}}"
        ) from exc
    if not any("<prompt>" in t for t in rendered):
        raise UsageError(f"{name} must pass {{prompt}} to the model")
    if need_model and not any("<model>" in t for t in rendered):
        raise UsageError(f"{name} must pass {{model}}, or the executor/judge model separation cannot be checked")


def parse_arms(specs: list[str]) -> dict[str, Path | None]:
    arms: dict[str, Path | None] = {}
    for spec in specs:
        name, sep, path = spec.partition("=")
        if not valid_name(name):
            raise UsageError(f"bad arm name {name!r}")
        if name in arms:
            raise UsageError(f"duplicate arm {name}")
        if sep:
            skill = Path(path)
            if not (skill / "SKILL.md").is_file():
                raise UsageError(f"arm {name}: {skill}/SKILL.md not found")
            arms[name] = skill
        elif name == "bare":
            arms[name] = None
        else:
            raise UsageError(f"arm {name} needs =SKILL_DIR (only 'bare' has none)")
    return arms


def prepare(fixtures: Path, split: str, work: Path, arms: dict[str, Path | None], skill_ignore: tuple[str, ...] = ()) -> None:
    try:
        data = json.loads(fixtures.read_text(encoding="utf-8"))
        entries = [f for f in data["fixtures"] if f.get("split") == split and f.get("kind") != "task"]
        has_tasks = any(f.get("split") == split and f.get("kind") == "task" for f in data["fixtures"])
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        raise UsageError(f"cannot read fixtures {fixtures}: {exc}") from exc
    if not entries and not has_tasks:
        raise UsageError(f"no fixtures in split {split}")
    fx = work / "fx"
    shutil.rmtree(fx, ignore_errors=True)
    base = fixtures.parent.resolve()
    seen: set[str] = set()
    for f in entries:
        fid, rel = f.get("id"), f.get("file")
        if not isinstance(fid, str) or not valid_name(fid) or not isinstance(rel, str):
            raise UsageError(f"fixture entry needs a plain string id and a file: {f}")
        if fid in seen:
            raise UsageError(f"duplicate fixture id {fid}")
        seen.add(fid)
        src = (base / rel).resolve()
        if not src.is_relative_to(base) or not src.is_file():
            raise UsageError(f"fixture source {rel} is missing or outside {base}")
        dst = fx / fid
        dst.mkdir(parents=True)
        shutil.copy(src, dst / src.name.removesuffix(".txt"))
    for name, skill in arms.items():
        shutil.rmtree(work / f"out_{name}", ignore_errors=True)
        shutil.rmtree(work / f"task_{name}", ignore_errors=True)
        shutil.rmtree(work / f"judge_{name}", ignore_errors=True)
        target = work / f"skill_{name}"
        shutil.rmtree(target, ignore_errors=True)
        if skill is not None:
            if work.resolve().is_relative_to(skill.resolve()):
                raise UsageError(f"--work {work} is inside the skill directory {skill}")
            shutil.copytree(skill, target, ignore=tally.skill_ignore(skill_ignore))


def run_one(args: argparse.Namespace, work: Path, arm: str, skill: Path | None, i: int) -> bool:
    out_dir = work / f"out_{arm}"
    out_dir.mkdir(exist_ok=True)
    out = out_dir / f"r{i}.json"
    out.unlink(missing_ok=True)
    sentence = SKILL_SENTENCE.format(skill=work / f"skill_{arm}") if skill else BARE_SENTENCE
    prompt = PROMPT.format(fx=work / "fx", arm_sentence=sentence, out=out)
    values = {
        "prompt": prompt,
        "model": args.model,
        "work": str(work),
        "fx": str(work / "fx"),
        "out": str(out),
        "out_dir": str(out_dir),
        "skill_dir": str(work / f"skill_{arm}") if skill else str(work / "fx"),
    }
    cmd = [token.format_map(values) for token in args.executor_cmd]
    try:
        res = subprocess.run(
            cmd, cwd=work, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=args.timeout, check=False
        )
        if res.returncode != 0 and not out.is_file():
            print(f"WARN: {arm} run {i}: executor exited {res.returncode}: {res.stderr.strip()[:200]}", file=sys.stderr)
    except (OSError, subprocess.TimeoutExpired) as exc:
        print(f"WARN: {arm} run {i}: {exc}", file=sys.stderr)
    return out.is_file()


def copy_inputs(src: Path, dst: Path) -> None:
    """Copy a task's inputs; `name.ext.txt` becomes `name.ext` so the fixture sources stay out of repository linters."""
    shutil.copytree(src, dst)
    for path in sorted(dst.rglob("*.txt")):
        target = path.with_name(path.stem)
        if path.is_file() and Path(path.stem[1:]).suffix and not target.exists():  # [1:] keeps `.env.txt` a dotfile name
            path.rename(target)


def run_task(args: argparse.Namespace, work: Path, arm: str, skill: Path | None, i: int, fid: str, task: dict) -> bool:
    run_dir = work / f"task_{arm}" / f"r{i}"
    workdir = run_dir / fid
    answer = run_dir / f"{fid}.answer.txt"
    shutil.rmtree(workdir, ignore_errors=True)
    answer.unlink(missing_ok=True)
    try:
        if task["inputs"] is not None:
            copy_inputs(task["inputs"], workdir)
        else:
            workdir.mkdir(parents=True)
    except OSError as exc:
        print(f"WARN: {arm} run {i} {fid}: cannot prepare the work copy: {exc}", file=sys.stderr)
        return False
    sentence = TASK_SKILL_SENTENCE.format(skill=work / f"skill_{arm}") if skill else TASK_BARE_SENTENCE
    prompt = TASK_PROMPT.format(task=task["prompt"], arm_sentence=sentence, fx=workdir, out=answer)
    values = {
        "prompt": prompt,
        "model": args.model,
        "work": str(work),
        "fx": str(workdir),
        "out": str(answer),
        "out_dir": str(run_dir),
        "skill_dir": str(work / f"skill_{arm}") if skill else str(workdir),
    }
    cmd = [token.format_map(values) for token in args.executor_cmd]
    transcript = run_dir / f"{fid}.transcript.txt"
    try:
        res = subprocess.run(
            cmd, cwd=work, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=args.timeout, check=False
        )
        transcript.write_text(res.stdout + "\n" + res.stderr, encoding="utf-8")
        if res.returncode != 0 and not answer.is_file():
            print(f"WARN: {arm} run {i} {fid}: executor exited {res.returncode}: {res.stderr.strip()[:200]}", file=sys.stderr)
    except (OSError, subprocess.TimeoutExpired) as exc:
        print(f"WARN: {arm} run {i} {fid}: {exc}", file=sys.stderr)
    return answer.is_file()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fixtures", required=True)
    ap.add_argument("--split", required=True, choices=["dev", "holdout"])
    ap.add_argument("--work", required=True)
    ap.add_argument("--arm", action="append", required=True)
    ap.add_argument("--executor-cmd", required=True, type=shlex.split)
    ap.add_argument("--model", default="")
    ap.add_argument("--runs", type=int, default=tally.DEFAULT_RUNS)
    ap.add_argument("--max-launches", type=int, default=tally.MAX_LAUNCHES)
    ap.add_argument("--max-fixtures", type=int, default=tally.MAX_FIXTURES)
    ap.add_argument(
        "--skill-ignore",
        action="append",
        default=[],
        metavar="PATTERN",
        help="file or directory name pattern (fnmatch, any depth) left out of the skill copy, e.g. scripts or *.png",
    )
    ap.add_argument("--parallel", type=int, default=8)
    ap.add_argument("--timeout", type=int, default=900)
    ap.add_argument("--judge-cmd", type=shlex.split, default=None)
    ap.add_argument("--judge-model", default="")
    ap.add_argument("--judge-repeats", type=int, default=tally.DEFAULT_JUDGE_REPEATS)
    args = ap.parse_args()
    try:
        if args.runs < 1 or args.parallel < 1 or args.timeout < 1:
            raise UsageError("--runs, --parallel and --timeout must be positive")
        check_template(args.executor_cmd)
        arms = parse_arms(args.arm)
        launches = tally.launches(args.fixtures, args.split, len(arms), args.runs, args.judge_repeats)
        tally.check_launches(launches, args.max_launches)  # before anything is prepared or launched
        tally.check_fixtures(tally.split_counts(args.fixtures, args.split)["fixtures"], args.split, args.max_fixtures)
        work = Path(args.work).resolve()
        work.mkdir(parents=True, exist_ok=True)
        prepare(Path(args.fixtures), args.split, work, arms, tuple(args.skill_ignore))
        tasks = task_fixtures.parse_tasks(args.fixtures, args.split, set())
        if any(t["rubric"] for t in tasks.values()):
            if not args.judge_cmd or not args.judge_model.strip():
                raise UsageError("rubric items need --judge-cmd and --judge-model")
            if not args.model.strip() or args.judge_model.strip().casefold() == args.model.strip().casefold():
                raise UsageError("the judge model must be named and differ from the executor --model")
            check_template(args.executor_cmd, "--executor-cmd", need_model=True)
            check_template(args.judge_cmd, "--judge-cmd", need_model=True)
    except (UsageError, task_fixtures.TaskInvalid, tally.InvalidInput) as exc:
        print(exc if isinstance(exc, tally.Estimate) else f"ERROR: {exc}", file=sys.stderr)
        return 2

    defects, guards, _, _ = tally.parse_fixtures(args.fixtures, args.split)
    seeded = bool(defects or guards)  # the same rule that tally.launches counts
    jobs = [(arm, skill, i, None) for arm, skill in arms.items() for i in range(1, args.runs + 1)] if seeded else []
    jobs += [(arm, skill, i, fid) for arm, skill in arms.items() for i in range(1, args.runs + 1) for fid in tasks]

    def go(j: tuple) -> bool:
        return (
            run_one(args, work, j[0], j[1], j[2]) if j[3] is None else run_task(args, work, j[0], j[1], j[2], j[3], tasks[j[3]])
        )

    with ThreadPoolExecutor(max_workers=args.parallel) as pool:
        done = list(pool.map(go, jobs))
        failed = [j for j, ok in zip(jobs, done, strict=True) if not ok]
        # round-robin over the arms (each arm's first failure, then each arm's second, ...) so a tight room is shared
        rank = {j: sum(1 for f in failed[:n] if f[0] == j[0]) for n, j in enumerate(failed)}
        failed.sort(key=lambda j: (rank[j], list(arms).index(j[0])))
        room = args.max_launches - launches  # a retry is a launch too, so it spends only what the budget leaves
        retry = failed[:room]
        redone = list(pool.map(go, retry))
    room -= len(retry)
    missing: dict[str, int] = {}
    dropped_runs: dict[str, set] = {arm: set() for arm in arms}
    for n, (j, ok) in enumerate(zip(failed, redone + [False] * (len(failed) - len(retry)), strict=True)):
        if not ok:
            why = "it failed again on its retry" if n < len(retry) else "not retried: --max-launches left no room"
            print(f"WARN: {j[0]} run {j[2]}{'' if j[3] is None else ' ' + j[3]} dropped, {why}", file=sys.stderr)
            missing[j[0]] = missing.get(j[0], 0) + 1
            dropped_runs[j[0]].add(j[2])
    for arm, dropped in dropped_runs.items():  # a run missing on any fixture is dropped whole, on seeded and task alike
        for i in dropped:
            (work / f"out_{arm}" / f"r{i}.json").unlink(missing_ok=True)
            shutil.rmtree(work / f"task_{arm}" / f"r{i}", ignore_errors=True)
    finished = {arm: args.runs - len(d) for arm, d in dropped_runs.items()}
    if len(set(finished.values())) > 1:
        counts = ", ".join(f"{arm} {n}" for arm, n in finished.items())
        print(
            f"ERROR: arms finished different run counts ({counts}), so they are not comparable; re-run with a "
            "--max-launches that leaves room to retry every failed run",
            file=sys.stderr,
        )
        return 2

    summary: dict[str, dict] = {}
    judged: dict[str, dict] = {}
    for arm in arms:
        metrics = work / f"metrics_{arm}.json"
        cmd = [sys.executable, str(TALLY), "score", "--fixtures", args.fixtures, "--split", args.split, "--out", str(metrics)]
        if seeded:
            cmd += ["--findings", str(work / f"out_{arm}")]
        if tasks:
            cmd += ["--task-runs", str(work / f"task_{arm}")]
        if any(t["rubric"] for t in tasks.values()):
            res = subprocess.run(
                [
                    sys.executable,
                    str(JUDGE),
                    "--fixtures",
                    args.fixtures,
                    "--split",
                    args.split,
                    "--task-runs",
                    str(work / f"task_{arm}"),
                    "--out",
                    str(work / f"judge_{arm}"),
                    "--judge-cmd",
                    shlex.join(args.judge_cmd),
                    "--judge-model",
                    args.judge_model,
                    "--executor-model",
                    args.model,
                    "--repeats",
                    str(args.judge_repeats),
                    "--max-retries",
                    str(room),
                    "--parallel",
                    str(args.parallel),
                    "--timeout",
                    str(args.timeout),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            if res.returncode != 0:
                print(f"ERROR: judging arm {arm} failed: {res.stderr.strip()}", file=sys.stderr)
                return 2
            judged[arm] = json.loads(res.stdout.strip().splitlines()[-1])
            room -= judged[arm]["retries"]
            if judged[arm].get("missing"):
                print(
                    f"ERROR: judging arm {arm}: {judged[arm]['missing']} judgment(s) missing (a failed judgment is "
                    "retried only while --max-launches has room); re-run, a partial judgment set would skew the rubric score",
                    file=sys.stderr,
                )
                return 2
            cmd += ["--judgments", str(work / f"judge_{arm}")]
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if res.returncode != 0:
            print(f"ERROR: scoring arm {arm} failed: {res.stderr.strip()}", file=sys.stderr)
            return 2
        summary[arm] = json.loads(metrics.read_text(encoding="utf-8"))
        if arm in judged:  # recorded so `decide` can refuse to compare measurements judged differently
            summary[arm].update({"judge_model": args.judge_model, "judge_repeats": args.judge_repeats})
            metrics.write_text(json.dumps(summary[arm], indent=2) + "\n", encoding="utf-8")
    print(
        json.dumps(
            {
                "split": args.split,
                "launches": launches,
                "retries": args.max_launches - launches - room,
                "model": args.model,
                "judge_model": args.judge_model,
                "judged": judged,
                "missing": missing,
                "arms": summary,
            }
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
