# Tagging (TAG)

**TAG-01 (MUST): Apply Name via merge(local.tags, { Name = "..." })**

Check: Do tags on directly declared `aws_*` resources use merge pattern with common tags?
Why: Individual Name tag settings and unused merge function cause lack of consistency and tag management difficulties
Fix: Use `merge` function for common tags + individual Name
Scope: Direct resources only. Do not flag module calls (registry or in-repo) for a missing `Name` merge: whether a module sets `Name` itself (for example from its `name` input) depends on its internals. Evaluate module inputs under CFG-03 instead, and report a module's missing `Name` only when its documentation at the pinned version shows it is not set.
