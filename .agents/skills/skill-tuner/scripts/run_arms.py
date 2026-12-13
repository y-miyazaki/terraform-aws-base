#!/usr/bin/env python3
"""Run fresh-context executors for each arm on one fixture split, then score every arm.

  run_arms.py --fixtures FILE --split dev|holdout --work DIR
              --arm bare --arm NAME=SKILL_DIR ... --executor-cmd TEMPLATE [--model NAME]
              [--runs 5] [--parallel 8] [--timeout 900]

An arm is `bare` (no skill) or `NAME=SKILL_DIR` (a directory holding SKILL.md and references/).
Writes `DIR/metrics_<arm>.json` per arm (tally.py score output) and prints one JSON summary line.
TEMPLATE is the executor command line (split like a shell would, no shell is run). Each token may use
{prompt} {model} {work} {fx} {out} {out_dir} {skill_dir}; {skill_dir} is the arm's skill copy, or the
fixtures directory for `bare`. The executor must run in a fresh context, read the fixtures, and write
the findings JSON to {out}; where the prompt cannot reach, grant access to {fx}, {out_dir} and {skill_dir}.
A run whose findings file is missing is run once more; runs still missing are scored without it
and reported under `missing`.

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

TALLY = Path(__file__).with_name("tally.py")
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


def check_template(template: list[str]) -> None:
    """Reject a template that cannot be filled or would not pass the prompt (a literal brace needs `{{`/`}}`)."""
    probe = {k: f"<{k}>" for k in PLACEHOLDERS}
    try:
        rendered = [t.format_map(probe) for t in template]
    except (KeyError, ValueError, IndexError, AttributeError, TypeError) as exc:
        raise UsageError(f"--executor-cmd: unusable placeholder or brace ({exc!r}); known: "
                         f"{', '.join('{' + k + '}' for k in PLACEHOLDERS)}; write a literal brace as {{{{ or }}}}") from exc
    if not any("<prompt>" in t for t in rendered):
        raise UsageError("--executor-cmd must pass {prompt} to the executor")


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


def prepare(fixtures: Path, split: str, work: Path, arms: dict[str, Path | None]) -> None:
    try:
        data = json.loads(fixtures.read_text(encoding="utf-8"))
        entries = [f for f in data["fixtures"] if f.get("split") == split]
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        raise UsageError(f"cannot read fixtures {fixtures}: {exc}") from exc
    if not entries:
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
        target = work / f"skill_{name}"
        shutil.rmtree(target, ignore_errors=True)
        if skill is not None:
            target.mkdir(parents=True)
            shutil.copy(skill / "SKILL.md", target / "SKILL.md")
            if (skill / "references").is_dir():
                shutil.copytree(skill / "references", target / "references")


def run_one(args: argparse.Namespace, work: Path, arm: str, skill: Path | None, i: int) -> bool:
    out_dir = work / f"out_{arm}"
    out_dir.mkdir(exist_ok=True)
    out = out_dir / f"r{i}.json"
    out.unlink(missing_ok=True)
    sentence = SKILL_SENTENCE.format(skill=work / f"skill_{arm}") if skill else BARE_SENTENCE
    prompt = PROMPT.format(fx=work / "fx", arm_sentence=sentence, out=out)
    values = {"prompt": prompt, "model": args.model, "work": str(work), "fx": str(work / "fx"), "out": str(out),
              "out_dir": str(out_dir), "skill_dir": str(work / f"skill_{arm}") if skill else str(work / "fx")}
    cmd = [token.format_map(values) for token in args.executor_cmd]
    try:
        res = subprocess.run(cmd, cwd=work, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                             timeout=args.timeout, check=False)
        if res.returncode != 0 and not out.is_file():
            print(f"WARN: {arm} run {i}: executor exited {res.returncode}: {res.stderr.strip()[:200]}", file=sys.stderr)
    except (OSError, subprocess.TimeoutExpired) as exc:
        print(f"WARN: {arm} run {i}: {exc}", file=sys.stderr)
    return out.is_file()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fixtures", required=True)
    ap.add_argument("--split", required=True, choices=["dev", "holdout"])
    ap.add_argument("--work", required=True)
    ap.add_argument("--arm", action="append", required=True)
    ap.add_argument("--executor-cmd", required=True, type=shlex.split)
    ap.add_argument("--model", default="")
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--parallel", type=int, default=8)
    ap.add_argument("--timeout", type=int, default=900)
    args = ap.parse_args()
    try:
        if args.runs < 1 or args.parallel < 1 or args.timeout < 1:
            raise UsageError("--runs, --parallel and --timeout must be positive")
        check_template(args.executor_cmd)
        arms = parse_arms(args.arm)
        work = Path(args.work).resolve()
        work.mkdir(parents=True, exist_ok=True)
        prepare(Path(args.fixtures), args.split, work, arms)
    except UsageError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    jobs = [(arm, skill, i) for arm, skill in arms.items() for i in range(1, args.runs + 1)]
    with ThreadPoolExecutor(max_workers=args.parallel) as pool:
        done = list(pool.map(lambda j: run_one(args, work, j[0], j[1], j[2]), jobs))
        retry = [j for j, ok in zip(jobs, done) if not ok]
        redone = list(pool.map(lambda j: run_one(args, work, j[0], j[1], j[2]), retry))
    missing: dict[str, int] = {}
    for j, ok in zip(retry, redone):
        if not ok:
            missing[j[0]] = missing.get(j[0], 0) + 1

    summary: dict[str, dict] = {}
    for arm in arms:
        metrics = work / f"metrics_{arm}.json"
        res = subprocess.run([sys.executable, str(TALLY), "score", "--fixtures", args.fixtures, "--split", args.split,
                              "--findings", str(work / f"out_{arm}"), "--out", str(metrics)],
                             capture_output=True, text=True, check=False)
        if res.returncode != 0:
            print(f"ERROR: scoring arm {arm} failed: {res.stderr.strip()}", file=sys.stderr)
            return 2
        summary[arm] = json.loads(metrics.read_text(encoding="utf-8"))
    print(json.dumps({"split": args.split, "model": args.model, "missing": missing, "arms": summary}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
