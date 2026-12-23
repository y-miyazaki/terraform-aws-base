#!/usr/bin/env python3
"""Check or fix argument order in Terraform blocks following the Terraform style guide (ORD-01).

Scope: top-level arguments of ``resource``, ``data``, ``module``, ``output`` and ``variable`` blocks,
and of ``locals`` blocks with ``--alphabetical`` only (the style guide has no order for locals; they are
sorted A-Z, and a block with a section comment is skipped so grouped locals stay intact).
``provider``, ``terraform`` blocks and the
contents of nested blocks / object literals are left untouched.

``output`` and ``variable`` blocks follow the style guide order instead: ``output`` is type,
description, value, sensitive; ``variable`` is type, description, default, sensitive. Every
other argument follows (all arguments form one group), then nested blocks
(``precondition``, ``validation``) and, last after a blank line, depends_on.

Layout of a rewritten block (follows the Terraform style guide). Two repository
conventions that the style guide does not define are opt-in:
``--alphabetical`` sorts the ordinary arguments A-Z (otherwise they keep their relative
order), and ``--meta-keys`` keeps ``create``, ``is_enabled`` and ``region`` near the top
(otherwise they are ordinary arguments).

  1. count, for_each, provider, providers   (meta-arguments, listed first)
  2. source, version                        (module only)
  3. create, is_enabled, region             (--meta-keys)
  4. every other argument                   (``--alphabetical``: A-Z; ``tags`` is ordinary)
  5. nested blocks, grouped by type         (first appearance order; order within a type is kept)
  6. lifecycle block
  7. depends_on

Groups are separated by one blank line. In a resource or data block, groups 3 and 4 form one group.
Nested blocks are separated by one blank line, except consecutive blocks of the same type
(for example several ``provisioner`` blocks), which stay together; blocks of one type are
gathered at the position of the first one, and their order among themselves is kept.
A block header may carry a trailing ``#`` or ``//`` comment (``resource "a" "b" { # note``);
a ``/* */`` comment after the opening brace is not recognized.

Comment lines directly above an argument travel with it. A block that contains a
comment separated from the following argument by a blank line (a section comment)
is reported as skipped and never rewritten, because moving arguments would
orphan that comment.

Safety net: before a file is written the rewritten text must contain exactly the
same non-blank lines (whitespace-normalized) as the original and must be stable
when processed again. A file failing either check is not written and is reported
as an error.

Exit status: 0 = nothing to do / fixed, 1 = violations found (check mode),
2 = internal error or unreadable file.
"""

from __future__ import annotations

import argparse
import collections
import contextlib
import re
import sys
import tempfile
from pathlib import Path

HEAD_KEYS = ("count", "for_each", "provider", "providers")
SOURCE_KEYS = ("source", "version")  # module blocks only
META_KEYS = ("create", "is_enabled", "region")  # enabled by --meta-keys
TAIL_KEYS = ("depends_on",)
FIXED_ORDER_KEYS = {  # blocks whose leading arguments have a fixed order in the style guide
    "output": ("type", "description", "value", "sensitive"),
    "variable": ("type", "description", "default", "sensitive"),
}
LIFECYCLE = "lifecycle"

BLOCK_RE = re.compile(r'^((resource|data|module|output|variable)\s+"[^"]+"(\s+"[^"]+")?|locals)\s*\{\s*(#.*|//.*)?$')
ATTR_RE = re.compile(r"^\s*([A-Za-z_][\w-]*)\s*=(?!=)")
NESTED_RE = re.compile(r'^\s*([A-Za-z_][\w-]*)(\s+("[^"]*"|[\w-]+))*\s*\{')
HEREDOC_RE = re.compile(r"<<-?\s*([A-Za-z_]\w*)\s*$")

EXCLUDED_DIRS = frozenset({".terraform", ".git", "apm_modules", "node_modules", "tmp"})
HEREDOC_DEPTH = 99


class Item:
    """One top-level argument or nested block together with its leading comments."""

    def __init__(self, kind: str, name: str, lines: list[str]) -> None:
        self.kind = kind
        self.name = name
        self.lines = lines


def line_depths(lines: list[str]) -> list[int]:
    """Return the bracket depth at the start of each line.

    Strings, ``${}`` / ``%{}`` interpolations, comments and heredocs are tracked so
    that braces inside them do not change the depth. Heredoc bodies get HEREDOC_DEPTH.
    """
    depths: list[int] = []
    depth = 0
    stack: list[list] = []  # ["S"] string, ["I", open_brace_count] interpolation
    heredoc: str | None = None
    in_block_comment = False

    for line in lines:
        depths.append(depth)
        if heredoc is not None:
            depths[-1] = HEREDOC_DEPTH
            if line.strip() == heredoc:
                heredoc = None
            continue

        i = 0
        n = len(line)
        while i < n:
            c = line[i]
            if in_block_comment:
                if line.startswith("*/", i):
                    in_block_comment = False
                    i += 2
                else:
                    i += 1
                continue

            top = stack[-1][0] if stack else "C"
            if top == "S":
                if c == "\\":
                    i += 2
                elif c == '"':
                    stack.pop()
                    i += 1
                elif c in "$%" and line.startswith(c + c + "{", i):  # escaped $${ / %%{
                    i += 3
                elif c in "$%" and line.startswith(c + "{", i):
                    stack.append(["I", 0])
                    i += 2
                else:
                    i += 1
                continue

            # code or interpolation expression
            if c == '"':
                stack.append(["S"])
            elif c == "#" or line.startswith("//", i):
                break
            elif line.startswith("/*", i):
                in_block_comment = True
                i += 2
                continue
            elif top == "I":
                if c == "{":
                    stack[-1][1] += 1
                elif c == "}":
                    if stack[-1][1] == 0:
                        stack.pop()
                    else:
                        stack[-1][1] -= 1
            elif c in "{[(":
                depth += 1
            elif c in "}])":
                depth -= 1
            elif c == "<" and line.startswith("<<", i):
                match = HEREDOC_RE.match(line[i:].rstrip("\r\n"))
                if match:
                    heredoc = match.group(1)
                    break
            i += 1

        # A quoted string never spans lines; drop a dangling one (malformed input).
        while stack and stack[-1][0] == "S":
            stack.pop()
    return depths


def split_items(lines: list[str], depths: list[int], indexes: list[int]) -> tuple[list[Item], list[str], bool] | None:
    """Split a block body into items.

    Returns (items, trailing_comments, has_section_comment) or None when the body
    contains something this tool does not understand.
    """
    items: list[Item] = []
    pending: list[str] = []
    current: Item | None = None
    has_section_comment = False

    for k in indexes:
        line = lines[k]
        if depths[k] > 1:
            if current is None:
                return None
            current.lines.append(line)
            continue

        current = None
        stripped = line.strip()
        if stripped == "":
            if any(p.strip() for p in pending):
                has_section_comment = True
            pending.append(line)
            continue
        if stripped.startswith(("#", "//", "/*")):
            pending.append(line)
            continue

        attr = ATTR_RE.match(line)
        nested = NESTED_RE.match(line)
        if attr:
            current = Item("attr", attr.group(1), pending + [line])
        elif nested:
            current = Item("block", nested.group(1), pending + [line])
        else:
            return None
        pending = []
        items.append(current)

    trailing = [p for p in pending if p.strip()]
    return items, trailing, has_section_comment


def blocks_separated(items: list[Item]) -> bool:
    """Return True when every nested block is preceded by the blank line the layout requires.

    A block needs one blank line before it unless it directly follows a block of the same type.
    """
    for index, item in enumerate(items):
        if item.kind != "block" or index == 0:
            continue
        previous = items[index - 1]
        wanted = previous.kind != "block" or previous.name != item.name
        if wanted != (not item.lines[0].strip()):
            return False
    return True


def reorder_body(
    lines: list[str],
    depths: list[int],
    indexes: list[int],
    block_type: str,
    meta_keys: bool = False,
    alphabetical: bool = False,
) -> tuple[list[str] | None, str]:
    """Return (new_body, status). new_body is None when nothing changes."""
    parsed = split_items(lines, depths, indexes)
    if parsed is None:
        return None, "unsupported"
    items, trailing, has_section_comment = parsed

    attrs = [it for it in items if it.kind == "attr"]
    blocks = [it for it in items if it.kind == "block"]
    names = [a.name for a in attrs]
    if len(set(names)) != len(names):
        return None, "duplicate"

    def pick(keys: tuple[str, ...]) -> list[Item]:
        return [a for key in keys for a in attrs if a.name == key]

    is_module = block_type == "module"
    fixed = FIXED_ORDER_KEYS.get(block_type)
    is_locals = block_type == "locals"
    head = [] if fixed or is_locals else pick(HEAD_KEYS)
    meta = pick(fixed) if fixed else (pick(META_KEYS) if meta_keys and not is_locals else [])
    tail = [] if is_locals else pick(TAIL_KEYS)
    source = pick(SOURCE_KEYS) if is_module else []
    placed = {id(a) for a in head + source + meta + tail}
    rest = [a for a in attrs if id(a) not in placed]
    if alphabetical:
        rest.sort(key=lambda a: a.name)
    lifecycle = [b for b in blocks if b.name == LIFECYCLE]
    other_names = list(dict.fromkeys(b.name for b in blocks if b.name != LIFECYCLE))
    other_blocks = [b for name in other_names for b in blocks if b.name == name]

    desired = head + source + meta + rest + other_blocks + lifecycle + tail
    if [id(x) for x in desired] == [id(x) for x in items] and (has_section_comment or blocks_separated(items)):
        return None, "ok"
    if has_section_comment:
        return None, "section-comment"

    out: list[str] = []

    def emit(group: list[Item], blank_before: bool) -> None:
        if not group:
            return
        if blank_before and out:
            out.append("")
        for it in group:
            body = list(it.lines)
            while body and not body[0].strip():
                body.pop(0)
            out.extend(body)

    if is_module:
        emit(head, False)
        emit(source, True)
        emit(meta, True)
        emit(rest, True)
    else:
        emit(head, False)
        emit(meta + rest, True)
    previous: Item | None = None
    for block in other_blocks:
        emit([block], previous is None or previous.name != block.name)
        previous = block
    emit(lifecycle, True)
    emit(tail, True)
    out.extend(trailing)
    return out, "changed"


def process_text(text: str, meta_keys: bool = False, alphabetical: bool = False) -> tuple[str, list[str], list[str]]:
    """Rewrite text. Returns (new_text, changed_block_headers, skipped_descriptions)."""
    lines = text.split("\n")
    depths = line_depths(lines)
    out: list[str] = []
    changed: list[str] = []
    skipped: list[str] = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if depths[i] != 0 or not BLOCK_RE.match(line) or (not alphabetical and line.startswith("locals")):
            out.append(line)
            i += 1
            continue

        end = i + 1
        while end < len(lines) and not (depths[end] == 1 and lines[end].strip() == "}"):
            end += 1
        if end >= len(lines):
            out.extend(lines[i:])
            skipped.append(f"{line.strip()} (line {i + 1}): unterminated block")
            break

        indexes = list(range(i + 1, end))
        block_type = re.match(r"\w+", line).group()
        body, status = reorder_body(lines, depths, indexes, block_type, meta_keys, alphabetical)
        if body is None:
            out.extend(lines[i : end + 1])
            if status in ("unsupported", "duplicate", "section-comment"):
                skipped.append(f"{line.strip()} (line {i + 1}): {status}")
        else:
            out.append(line)
            out.extend(body)
            out.append(lines[end])
            changed.append(f"{line.strip()} (line {i + 1})")
        i = end + 1
    return "\n".join(out), changed, skipped


def normalized(text: str) -> collections.Counter:
    return collections.Counter(re.sub(r"\s+", " ", x.strip()) for x in text.split("\n") if x.strip())


def verify(original: str, rewritten: str, meta_keys: bool = False, alphabetical: bool = False) -> str | None:
    """Return an error description when the rewrite is unsafe, else None."""
    if normalized(original) != normalized(rewritten):
        return "rewritten text does not contain the same lines as the original"
    again, changed, _ = process_text(rewritten, meta_keys, alphabetical)
    if changed or again != rewritten:
        return "rewrite is not stable (second pass changes the file)"
    return None


def collect_files(paths: list[str]) -> list[Path]:
    files: list[Path] = []
    for raw in paths:
        path = Path(raw)
        if path.is_dir():
            files.extend(
                found for found in sorted(path.rglob("*.tf")) if not EXCLUDED_DIRS.intersection(found.relative_to(path).parts)
            )
        elif path.suffix == ".tf" and path.is_file():
            files.append(path)
        else:
            print(f"WARN: skipped (not a .tf file or directory): {raw}", file=sys.stderr)
    return files


def write_atomically(path: Path, text: str) -> None:
    """Replace ``path`` with ``text`` so an interrupt never leaves a truncated file.

    The text goes to a temporary file in the same directory (same filesystem, so the
    final ``os.replace`` is atomic) and the original file mode is carried over.
    """
    directory = path.parent if str(path.parent) else Path()
    handle = tempfile.NamedTemporaryFile(  # noqa: SIM115 - closed by `with handle` below; delete=False keeps it for the replace
        "w", encoding="utf-8", newline="", dir=directory, prefix=f".{path.name}.", delete=False
    )
    try:
        with handle:
            handle.write(text)
        temp = Path(handle.name)
        temp.chmod(path.stat().st_mode & 0o7777)
        temp.replace(path)
    except BaseException:
        with contextlib.suppress(OSError):
            Path(handle.name).unlink()
        raise


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Check or fix argument order in Terraform blocks following the Terraform style guide (ORD-01)."
    )
    parser.add_argument("paths", nargs="+", help="Terraform files or directories (searched recursively)")
    parser.add_argument("--fix", action="store_true", help="rewrite files in place (default: check only)")
    parser.add_argument(
        "--alphabetical",
        action="store_true",
        help="opt-in: sort the ordinary arguments alphabetically (ORD-01; default: keep their order)",
    )
    parser.add_argument(
        "--meta-keys",
        action="store_true",
        help="opt-in: keep create/is_enabled/region at the top of resource, data and module blocks",
    )
    args = parser.parse_args(argv)

    violations = 0
    errors = 0
    for path in collect_files(args.paths):
        try:
            with path.open(encoding="utf-8", newline="") as handle:
                original = handle.read()
        except (OSError, UnicodeDecodeError) as exc:
            print(f"ERROR: cannot read {path}: {exc}", file=sys.stderr)
            errors += 1
            continue

        rewritten, changed, skipped = process_text(original, args.meta_keys, args.alphabetical)
        for item in skipped:
            print(f"SKIP {path}: {item}", file=sys.stderr)
        if not changed:
            continue

        problem = verify(original, rewritten, args.meta_keys, args.alphabetical)
        if problem:
            print(f"ERROR: {path}: {problem}; file left unchanged", file=sys.stderr)
            errors += 1
            continue

        if args.fix:
            write_atomically(path, rewritten)
            print(f"FIXED {path} ({len(changed)} block(s))")
        else:
            violations += 1
            print(f"ORD-01 {path}:")
            for item in changed:
                print(f"  arguments not in the expected order: {item}")

    if errors:
        return 2
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
