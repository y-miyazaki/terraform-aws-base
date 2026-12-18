# Checklist

## Evidence (EVID)

- EVID-01: Cite the production file, the behavior each new test asserts, and where the expected behavior comes from (docs, comments, callers, existing tests, issue, or the name and contract of the unit). Behavior known only from running the code is not a spec source; it supports only a labelled characterization test (TEST-08).
- EVID-02: When the target is selected again under SKILL.md Target selection step 4 (ledger or `## Open Rejections`), state the new reason in Overview.

## Test quality (TEST)

- TEST-01: Every test asserts an observable result (return value, side effect, error path). No test may pass regardless of the implementation.
- TEST-02: Do not assert only on mocks. Mock external boundaries; assert on the unit's own behavior.
- TEST-03: Follow the nearest existing test file's layout, helpers, and naming.
- TEST-04: Tests are deterministic: no time-of-day, no randomness without a fixed seed, no network.
- TEST-05: Every new test passed the mutation proof of SKILL.md Apply step 5, or the step was skipped under its own conditions and the skip is stated in `## Verification`.
- TEST-06: Name the break before writing the test body: the production change that should make it fail. A test that only a deliberate redesign can fail (a constant's value, message wording, private structure) is a change detector; assert the behavior that depends on the decision instead.
- TEST-07: Derive each expected value from the spec source (EVID-01), as a literal or a hand-checked fixture. Never recompute it with the code under test or its helpers, and never copy it from the output of running the code, except in a labelled characterization test (TEST-08).
- TEST-08: When the code's actual behavior contradicts its spec source, do not pin the actual output. Report the suspected production bug in Overview, naming the production file and the contradicting behavior; the target stays in `### Changes` for the behaviors that were tested, and goes to `### Deferred` only when no behavior is left to test. When no spec source exists and the behavior can only be observed, the test is a characterization test: say so in its name or comment and in `### Changes`.

## Edit boundary (EDIT)

- EDIT-01: Touch only `Allowed paths` and no denylisted path ([category-scope.md](category-scope.md)).
- EDIT-02: Leave production code unmodified; no production file differs from before the run ([category-scope.md](category-scope.md) Not allowed). A suspected production bug follows TEST-08.
- EDIT-03: Never delete, skip, comment out, or loosen an existing test or assertion ([category-scope.md](category-scope.md) Not allowed).

## Honesty (HON)

- HON-01: Run the repository's existing test command for the new tests when available and report the actual result in `## Verification`. When you cannot run it, write the command and the expected result in the Check cell and set Result to `skip` (the caller says tests are not run here) or `blocked` (no tooling). Never write that tests passed without running them.
