# Tech-Debt Checklist

Gate IDs are for agent self-check and Deferred/Watch reasons. Finding identity in reports remains **path + kind + snippet/metric** — not these IDs.

## Classification

Read [category-debt-taxonomy.md](category-debt-taxonomy.md) first. For each signal/hotspot:

### CLASS-01: Category, severity, nature

1. Assign one primary `category` using the decision order in the taxonomy
2. Assign severity → persisted report section (Critical / High-Priority / Watch / Dismissed) and PR row placement (`### Candidates` / `### Watch` for survey; `### Changes` / `### Deferred` for apply)
3. Add `nature` only when narrative evidence is clear (snippet, ADR, trade-off note) — omit for metrics-only signals (churn, `eol_hint`, `pin_drift`)
4. Read each churn hotspot per the taxonomy's Hotspots section; do not file churn alone as a finding
5. Merge signals with one root cause into one finding with all locations

- **PASS** if every Candidate row has category + severity mapping, and every signal and hotspot is accounted for once: in exactly one persisted section when the report file is written, otherwise in a Candidates or Watch row or the dismissed count in Overview

### CLASS-02: Delegate

- [ ] Assign Delegate per taxonomy row (`refactor`, `docs-updater`, `self`, `human`, …)
- [ ] Structural work → Delegate `refactor` (do not apply structural edits in this skill)
- **PASS** if no finding lacks a Delegate when Candidates are emitted

## Detect vs lint

### CLASS-03: Detect facts only

- [ ] Classify detect facts only. Do not run or restate linter/SAST results
- [ ] Use `code_quality` for maintainability inferred from markers/churn plus context — not linter metric duplication
- [ ] Markers (`todo_comment`, `fixme`, `hack`, `xxx`) are secondary — default to Watch (Dismissed when the text is fixture, example, or test input, or states no actionable work) unless **systemic** (same marker theme or debt pattern across multiple core files, packages, or architectural boundaries — not an isolated comment)
- **PASS** if no Candidate restates a linter metric as its sole evidence

## Out of scope

Report EOL/deprecation facts; do not recommend new-technology or tool migration playbooks.

## Scope

### SCOPE-01: Allowlist and caps

- [ ] On the automation path, respect caller `allowlist` / `denylist` per [category-scope.md](category-scope.md) (allowlist in `## Constraints`; denylist enforced by checker)
- [ ] Read source outside the allowlist for evidence only — never edit it
- [ ] Cap Critical + High-Priority persisted findings at 25; retain all Critical first, then High-Priority until the cap; defer overflow to Watch with a truncation note
- [ ] Do not invent APIs, paths, metrics, ownership, or CVEs — omit a finding (or classify it Dismissed) rather than fabricate evidence
- **PASS** if no edit or report write escapes allowlist/denylist

## Evidence

### EVID-01: Read before classify

- [ ] Cite `path` + `line` (or hotspot metric) from detect facts
- [ ] Read ±30 lines around each signal before classifying
- [ ] Prefer taxonomy source language in `Reason` (e.g. "maintainability / complexity", "version lock", "wrong Diátaxis form")
- **PASS** if every non-Dismissed finding has path-level evidence from the tree

### EVID-02: Previous report comparison

When `previous_report` is set and readable, match findings by **identity**, not line number alone — load comparison rules below (and the previous file) when that path exists:

| Priority | Identity key                                      | Notes                                             |
| -------- | ------------------------------------------------- | ------------------------------------------------- |
| 1        | `path` + `kind` + normalized `snippet` / Evidence | Strip whitespace; compare substantive text        |
| 2        | `path` + `kind`                                   | When snippet drifted but same marker or debt type |

- **Resolved**: identity in previous Critical/High/Watch tables absent from current signals/hotspots with no equivalent source evidence (Dismissed rows carry no ID and are not compared across runs)
- **Recurring**: same identity in both runs
- **Regression**: identity listed under previous "Resolved Since Previous" but present again this run
- **New**: identity in current run with no previous match

Do not mark Resolved when only `line` shifted but `path` + `kind` + snippet still match. Recurring findings keep their previous `TD-<nnn>` ID. A grouped row (several `Locations`) recurs when any member matches: it keeps its ID, new members join it, and members that are gone are dropped from it; when a row splits, the row with the most matching members keeps the ID.

- **PASS** if previous_report set ⇒ comparison labels are present, or the missing file is noted in Overview

## Edit

### EDIT-01: Closed-set apply only

- [ ] When `agent_edit_allowed` is `true`, write allowlisted `agent_report_file` (interactive runs with no report path skip the report and note it in Overview — SKILL.md Workflow step 7) and apply closed-set fixes only per [category-scope.md](category-scope.md)
- **PASS** if apply edits are closed-set only

## Output

### OUT-01: Survey vs apply shape

- [ ] Emit survey or apply shape per [common-output-format.md](common-output-format.md)
- [ ] Include `Category` (and `Nature` when set) on every row of tables that carry those columns, per [common-output-format.md](common-output-format.md)
- **PASS** if shapes are not mixed and Category is present on every row of those tables

## Examples

| Signal                                                 | Category                         | Section                   |
| ------------------------------------------------------ | -------------------------------- | ------------------------- |
| `TODO: extract shared validator` with clear call sites | `code_quality`                   | High-Priority             |
| `go.mod` pin on EOL major blocking upgrades            | `dependency_version`             | High-Priority or Critical |
| README still points at deleted workflow                | `documentation`                  | High-Priority             |
| Hardcoded secret-like token in sample config           | `security`                       | Critical (report only)    |
| High churn file, no concrete defect                    | —                                | Dismissed                 |
| `TODO: maybe later` with no actionable path            | —                                | Dismissed                 |
| Same `hack` marker theme across 3+ core service files  | `code_quality` or `architecture` | High-Priority or Watch    |
