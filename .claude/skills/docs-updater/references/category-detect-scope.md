# Detect Scope Axis

`--scope` is a **cursor axis**, not a universal "whole repo files" switch.

| Value    | Cursor                      | Meaning                                                             |
| -------- | --------------------------- | ------------------------------------------------------------------- |
| `range`  | Commit (`--since` required) | Universe members related to `<since>..HEAD`                         |
| `all`    | None                        | Full enumeration of this skill's domain universe, then caps/filters |
| `staged` | Index                       | Universe members in the git index — file-oriented skills only       |

A `--since` value that is not a commit in the repository is an error (`status: "error"`, exit 1), never an empty result.

`all` is not unbounded: skill caps still apply (hint limits, commit limits, run limits).

## File-oriented enumeration

When natural units are files: enumerate eligible paths, then apply this skill's glob filter when configured; unset/empty glob means no glob filter. When the user named paths/globs, resolve the universe from them **before** invoking detect: pass them as `--paths <comma-separated paths or globs>` when the detect script's usage lists `--paths`, otherwise narrow the universe yourself. `--paths` keeps a plain path and everything beneath it, and a glob matches the whole path (`*` also matches `/`, `**/` also matches zero directories); an empty value means no filter.

## Interactive discovery

1. Resolve universe from the prompt / Constraints (default = this skill's config).
2. If detect JSON is absent, run `scripts/` detect with the resolved scope (the script's default is `staged`; pass `--scope all` to survey every candidate, or `range` when the user named a SHA range).
3. Classify mechanical output.
4. **Agent complement:** read targets; add in-scope candidates detect cannot see. User-supplied URL/path/symbol is primary evidence when present.
5. Empty detect alone does not force no-op if complement found work.
6. For `all`, the candidate list is the survey universe, and the symbol map and claim verification (UV-07) anchor on the baseline diff resolved per [common-impact-map.md](common-impact-map.md#baseline). Docs the baseline diff does not touch are still checked for dead references and index/nav drift; their prose claims are verified only when the user asks for a full content audit, and are otherwise listed under Watch.

## This skill (`docs-updater`)

| Field         | Value                                                                                |
| ------------- | ------------------------------------------------------------------------------------ |
| Universe      | Candidate docs (`DOCS_UPDATER_DOC_GLOBS` or default markdown discovery)              |
| `all`         | Full candidate-doc enumeration (not working-tree diff)                               |
| `range`       | Impact from `<since>..HEAD` changes                                                  |
| `staged`      | Impact from cached diff (git hook / pre-commit)                                      |
| Detect script | `scripts/detect_changes.sh`                                                          |
| Path roles    | Interactive free-form → `all`; git hook → `staged`; automation with cursor → `range` |
