# Detect JSON schema

The skill detect script (`scripts/detect_test_gap.sh`) emits:

```json
{
  "status": "ok",
  "scope": "range",
  "since": "<ref>",
  "commit_range": "<ref>..HEAD",
  "skip": false,
  "hotspots": [{ "path": "src/a.sh", "kind": "churn", "count": 7, "window": "90.days" }],
  "gaps": [
    { "path": "src/b.go", "kind": "unpaired", "count": 4, "window": "90.days" },
    { "path": "src/c.py", "kind": "coverage", "pct": 25, "lines_found": 40, "lines_hit": 10 }
  ],
  "ledger": {
    "file": "<ledger-path>.json",
    "processed": [{ "path": "tests/foo_test.sh", "attempts": 1, "outcome": "pr_created", "processed_at": "2026-10-11T10:00:00Z" }]
  },
  "warnings": [],
  "verifier_context": "## test-gap ledger (recently processed test paths)\n..."
}
```

- `skip` is always `false`. Detect never states that tests are missing.
- `hotspots[]` lists frequently edited paths. They are hints, not findings.
- `gaps[]` lists language-neutral gap facts, also hints:
  - `unpaired`: a source file edited in the churn window (`count` edits) that no test file names (same normalized name, such as `foo_test`, `foo.test`, `test_foo`, `FooTest`, `foo_spec`) or mentions by file name as a whole word; a test that covers the file without naming it is missed, so confirm before treating it as untested. Test files are recognized by directory (`test`, `tests`, `spec`, `specs`, `__tests__`, `e2e`) and file-name conventions. Documentation and data extensions are skipped.
  - `coverage`: a file below `TEST_GAP_COVERAGE_MAX_PCT` (default 80) line coverage in the LCOV report named by `TEST_GAP_COVERAGE_FILE` (repository-relative; records of one file are summed; paths outside the checkout or missing from it are dropped), lowest first. The sensor is off when the variable is empty; the caller produces the report, detect never runs tests.
- `ledger.processed[]` lists recently processed test file paths. Selection rule (including `## Open Rejections`): [SKILL.md](../SKILL.md) Target selection step 4.
- `warnings[]` lists recoverable sensor problems (for example an invalid `since` ref).
- `status: "error"` is fatal: stop and report the error text.
- `verifier_context` is a markdown string listing `ledger.processed[]` paths (with attempts and outcome) so a verifying step (when the caller runs one) can confirm the target is not a recently processed one. It is an empty string when the ledger has no processed entries.
