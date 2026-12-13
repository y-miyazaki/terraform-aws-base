# Global Review Checks for Instructions Files

This file contains global checks applicable to all instructions files, covering general requirements and structural standards.

## General (G)

**G-01 (MUST): Front Matter**

Check: Front Matter contains the file-scope key for the file's format — `applyTo` plus `description` for package sources (`*.instructions.md`), `paths` for Claude rules (`.claude/rules/*.md`), `globs` plus `description` for Cursor `.mdc`, or the target agent's equivalent for other rule formats. Require `description` only for formats that define one.
Why: The scope key decides which files the rule is injected for, so a missing or wrong key silently disables the rule; formats such as Claude rules have no `description` field, so requiring one there produces a false failure
Fix: Add the format's scope key (`applyTo` / `paths` / `globs` / equivalent), and `description` where the format defines it

**G-02 (MUST): Title**

Check: Title clearly indicates purpose
Why: Unclear title makes file purpose difficult to identify, reduces searchability
Fix: Use clear, purpose-driven titles

**G-03 (MUST): applyTo Target Precision**

Check: Do scope globs (`applyTo`, `paths` in Claude rules, or `globs` in Cursor `.mdc`) match only intended instruction/rule paths after distribution (for example `.claude/rules/*.md`, not `.claude/**/*.md`)?
Why: Over-broad globs inject instruction-authoring rules into unrelated files (skills, docs) and hide missing companion coverage
Fix: Scope the glob key to package sources plus distributed rule paths (Cursor `.mdc`, Claude/Kiro rules), not entire agent trees

**G-04 (MUST): Portable Cross-References**

Check: Do agent-facing cross-links use stem-based wording such as companion X rules (stem `x`) instead of bare `*.instructions.md` filenames?
Why: APM renames instruction files per target (`bats.instructions.md` → `bats.mdc` / `bats.md`); bare source names do not exist at agent runtime
Fix: Prefer stem-based companion references; document the distribution mapping in Naming Conventions when relevant

**G-05 (MUST): Companion applyTo Coverage**

Check: When a companion instruction must guide production-file edits (for example tests paired with source), does `applyTo` include those production globs?
Why: Rules with only test/source-extension globs never inject when agents edit production files, so pairing obligations are skipped
Fix: Add production globs to the companion `applyTo` (for example `**/*.sh,**/*.bats`) and keep suite conventions in that companion file

## Structure (STRUCT)

**STRUCT-01 (MUST): Four Required Chapters Exist**

Check: Scope, Standards, Guidelines, and Testing and Validation chapters exist
Why: Missing required chapters cause information gaps, incomplete guidance, standardization failure
Fix: Ensure all 4 chapters (Scope → Standards → Guidelines → Testing and Validation)

**STRUCT-02 (MUST): Chapter Order Unified**

Check: Chapters follow Scope → Standards → Guidelines → Testing and Validation order
Why: Inconsistent chapter order reduces searchability and cross-file comparison difficulty
Fix: Standardize to specified order (Scope first, Testing and Validation last)

**STRUCT-03 (MUST): Heading Levels Appropriate**

Check: Heading hierarchy properly uses H2 (chapters) → H3 (subsections)
Why: Improper heading hierarchy reduces readability and obscures structure
Fix: Apply H2/H3 hierarchy rules, minimize H4 and beyond

**STRUCT-04 (SHOULD): Standards Chapter Subsections**

Check: When `### Naming Conventions` is present, is it the first Standards subsection? Omission is allowed when STD-01 says no non-obvious standards content exists.
Why: Forcing empty or default-only Standards subsections wastes tokens; when Naming Conventions exists, a stable first position keeps cross-file comparison easy
Fix: Place Naming Conventions first when present; otherwise start Standards with the first real domain standard subsection

**STRUCT-05 (MUST): Guidelines Chapter Subsections**

Check: Does the Guidelines chapter have domain rules first, followed by Anti-Patterns when that subsection exists, then Code Modification Guidelines? Judge a missing Anti-Patterns subsection under GUIDE-03, not here
Why: Inconsistent subsection order makes it harder to find specific types of guidance
Fix: Order subsections as: domain-specific rules → Anti-Patterns (when present) → Code Modification Guidelines

**STRUCT-06 (MUST): H3 Heading Format**

Check: Do H3 headings use `### Category Name (PREFIX)` for ItemID rule groups (for example `### Structure (STRUCT)`), and `### Name` for process/declaration sections (for example `### Code Modification Guidelines`)?
Why: Inconsistent H3 formats make the instruction file type unclear at a glance
Fix: Use `### Category Name (PREFIX)` for rule groups whose bullets carry `PREFIX-nn` ItemIDs; use `### Name` for non-rule sections

**STRUCT-07 (MUST): Concise Testing and Validation Chapter**

Check: Is `## Testing and Validation` limited to an optional on-demand skill pointer and notes for checks not covered by automation, without always-run recipes or "hooks/pre-commit handle X so do not run Y" explanations?
Why: Long validation catalogs and skip-explanations waste always-on tokens; detailed TEST/SEC criteria belong in Guidelines
Fix: Slim the chapter; keep review criteria IDs in Guidelines only

**STRUCT-08 (SHOULD): Critical MUST in Scope**

Check: When Guidelines are large, are critical MUST obligations (for example test pairing) reinforced with a short Scope bullet?
Why: Buried MUST rules are easy for agents to skip when only the top of the file is attended to
Fix: Add a concise Scope MUST that points to the full Guidelines rule ID
