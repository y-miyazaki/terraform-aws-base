# Versioning (VERS)

**VERS-01 (MUST): required_version matches project standard range**

Check: Does required_version match project standards?
Why: Terraform version mismatch and overly broad range cause no operation guarantee and team environment inconsistency
Fix: Specify project standard version range, follow documentation

**VERS-02 (MUST): Provider versions use >= lower, < upper form**

Check: Do provider versions have both lower and upper bounds?
Why: Insufficient provider version pinning and no upper bound cause unexpected breaking changes and operation failures
Fix: Use appropriate version constraints (`>= 4.0, < 5.0`), set upper bound

**VERS-03 (SHOULD): Pin external modules to an immutable version**

Check: Do registry modules pin an exact version, and do git sources pin a full commit SHA (release tag in a comment) rather than a branch or tag ref?
Why: A version range, branch, or git tag can resolve to different code later, causing unexpected changes and supply-chain risk; a full commit SHA is immutable
Fix: Set an exact `version` for registry modules; use `?ref=<full commit SHA>` with the tag in a comment for git sources
