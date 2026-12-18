# CI Sweeper Checklist

Gate IDs are for agent self-check and Deferred/Watch reasons. Failure identity in reports remains workflow / job / path / log excerpt — not these IDs.

## Classification

### CLASS-01: Failure type routing

- [ ] `regression` → `### Candidates` when `agent_edit_allowed` is `false`; `### Changes` when `agent_edit_allowed` is `true`
- [ ] `flake` → Watch-class (no auto-fix)
- [ ] `infra` / `env` → Watch-class (escalate to human)
- [ ] A fix over the file cap in [category-scope.md](category-scope.md) → Watch-class (no edits)
- [ ] Watch-class rows go under `### Watch` in survey shape and under `### Deferred` in apply shape (apply shape has no `### Watch`)
- [ ] Detect `failure_type` is a hint only — reclassify when `log_excerpt` contradicts it
- [ ] `ignored[]` → note in Overview when non-empty; omit dedicated section
- **PASS** if every failure has one primary classification row

## Scope

### SCOPE-01: Fix caps and path guards

- [ ] Respect path scope and the skill-specific limits (failure count, file cap) per [category-scope.md](category-scope.md)
- **PASS** if apply edits stay within scope and caps

## Verification

### VERIFY-01: Post-fix validation record

- [ ] After edits, run the repository's existing check for each fixed job when available; record commands and outcomes in `## Verification` (and Session Metrics on the automation path)
- **PASS** if apply claims match commands actually run

## Output

### OUT-01: Survey vs apply shape

- [ ] Emit survey or apply shape per [common-output-format.md](common-output-format.md)
- [ ] Shape follows `agent_edit_allowed` per the SKILL.md Workflow; reconcile per the apply rules in [common-output-format.md](common-output-format.md)
- [ ] **Deferred** failures MUST NOT leave edits in git diff — revert stray fixes before synthesis
- **PASS** if survey and apply shapes are not mixed

## Error handling

See the Error Handling table in [SKILL.md](../SKILL.md#error-handling).

## Examples

| Failure signal             | Classification | Section / action       |
| -------------------------- | -------------- | ---------------------- |
| Workflow lint (actionlint) | regression     | Fix workflow YAML only |
| Shell lint (shellcheck)    | regression     | Fix reported line only |
| Runner OOM in logs         | flake / infra  | Watch; escalate        |
