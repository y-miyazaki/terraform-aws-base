# Refactor Checklist

Gate IDs are for agent self-check and Deferred/Watch reasons. Candidate identity in reports remains **path / symbol / hint** — not these IDs.

## Intent

### INTENT-01: Classify before survey edits

- [ ] Intent is **structural** (default) or **architecture-improvement** per [category-contract.md](category-contract.md)
- [ ] Ambiguous wording and mixed triggers → **structural**; architecture triggers per [category-contract.md](category-contract.md) (Intent classification, Architecture-improvement triggers)
- **PASS** if intent is set before discovering candidates

### INTENT-02: Architecture path gates

- [ ] Architecture without user-approved slice → Phase A proposal only; Outcome `proposal` (automation Session Metrics only; interactive: state it in Overview); no apply
- [ ] Architecture Phase B → user names **one** approved slice, applied under the O2 cap ([category-contract.md](category-contract.md) O3)
- **PASS** if architecture never skips proposal → approve → one slice

## Survey

### SURVEY-01: Full in-scope discovery

- [ ] Phase A runs **before** any file edit when `agent_edit_allowed` is `true`; sole phase when `agent_edit_allowed` is `false` or when architecture lacks `approved_slice`
- [ ] Discover candidates in scope — automation: every `hints[]` entry; interactive structural: run optional detect for the resolved universe then Agent-complement (user paths/symbols always read); architecture Phase B: **only** the `approved_slice`
- [ ] Prefer structure-driven evidence (duplication, oversized unit, user-named symbol) — not lint/SAST smell scores
- [ ] Zero structural candidates → Outcome `no-op` (automation Session Metrics only; interactive: state it in Overview); stop (architecture proposal is not a no-op)
- **PASS** if every in-scope hint/path/slice was considered

### SURVEY-02: Apply vs watch marking

- [ ] Apply-worthy candidates → `### Candidates`; otherwise → `### Watch` ([common-output-format.md](common-output-format.md)) — do not put watch-only items in Candidates
- [ ] Cases in [category-contract.md](category-contract.md) "When not to apply (watch)" → **Watch**
- [ ] Suggested approach uses plain-language direction from evidence + [category-contract.md](category-contract.md) (dedupe, extract, clarify, shallow move) — load [category-techniques.md](category-techniques.md) when `agent_edit_allowed` is `true`
- **PASS** if no Candidates row is lint-primary or cross-boundary

### SURVEY-03: Read before classifying

- [ ] Read target files/symbols (or hint paths) before emitting Candidates
- **PASS** if every Candidate cites concrete evidence from the tree

## Apply

Load [category-techniques.md](category-techniques.md) when `agent_edit_allowed` is `true`.

### APPLY-01: Edit gate and batch

- [ ] Run only when `agent_edit_allowed` is `true` **and** `agent_edit_target` is `fix` (interactive default `agent_edit_allowed: false`; automation per `## Constraints`)
- [ ] Apply **every** candidate marked **apply** in survey order
- [ ] Pick **one** technique per candidate from [category-techniques.md](category-techniques.md)
- [ ] Failed gate for one candidate → revert that edit; record under **Deferred**; continue remaining candidates
- **PASS** if no apply edit runs unless both `agent_edit_allowed` is true and `agent_edit_target` is `fix`

### APPLY-02: Closed structural set

- [ ] Treat `duplication_block` as **logic duplication** — dedupe executable/shared logic, not documentation or comment-only templates
- [ ] When deduplicating logic, preserve file headers and symbol documentation unless consolidating documented behavior in the same edit
- [ ] Stay in the closed O1/O2 depth tiers and the Preserve behavior limits of [category-contract.md](category-contract.md); no one-shot cross-boundary apply or GoF introduction
- [ ] Automation apply: structural intent only; no architecture Phase A/B
- **PASS** if every edit is behavior-preserving O1/O2 structural work

## Verification

Load [category-verification.md](category-verification.md) when `agent_edit_allowed` is `true` (Phase B gates, downgrade, and apply-vs-watch for unverifiable candidates).

### VERIFY-01: Verification gates

- [ ] Follow [category-verification.md](category-verification.md): gate procedure, Downgrade, After Phase B, and When no gate is available
- **PASS** if apply claims match commands actually run

## Output

### OUT-01: Single result shape

- [ ] Pick **one** result shape per run — survey-only **or** apply — per [common-output-format.md](common-output-format.md) (interactive) or [common-output-format-automation.md](common-output-format-automation.md) (automation)
- [ ] Survey: omit `### Changes`, `### Deferred`, and `## Verification`
- [ ] Apply: omit `### Candidates` and `### Watch` (fold watch into **Deferred**)
- [ ] Do not put `O1`/`O2`/`O3`, intent labels, or Fowler technique names in user-facing tables
- [ ] Before PR synthesis (apply mode): reconcile **Changes** / **Deferred** with `git diff --name-only`
- [ ] Do not claim validation passed when commands failed or were not run
- [ ] Automation: when gates named in session instructions are unavailable, record under `## Session Metrics` and watch affected candidates
- **PASS** if survey and apply shapes are not mixed

## Error handling

See SKILL.md Error Handling. Checklist gates above cover survey/apply/verify; do not duplicate severity tables here.
