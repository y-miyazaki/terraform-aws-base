# Anti-Patterns (AP)

**AP-01 (SHOULD): Floating third-party action tags**

Check: Are third-party actions pinned only to a moving tag (for example `@v4`) without SHA pinning?
Why: Tags can be retargeted; compromised actions run with workflow permissions
Fix: Pin actions to full commit SHA; document exceptions in a comment
Note: `zizmor` reports unpinned `uses:` references. When validation output is supplied, take this ItemID's status from zizmor and cite it; still evaluate whether a documented exception comment justifies a tag pin.

**AP-02 (SHOULD): Overly broad workflow permissions**

Check: Is `permissions` missing (so the repository default token scope applies), or does it grant `write-all` or unnecessary `write` scopes at workflow level?
Why: Excess permissions amplify impact when a step or action is compromised
Fix: Set least-privilege `permissions` per job; add writes only where required. Check what the job's actions use: `actions/upload-artifact` and `actions/download-artifact` authenticate with the Actions runtime token and need no `actions: write`.
Note: `ghalint` and `zizmor` report missing or overly broad `permissions` declarations (for example `write-all`). When validation output is supplied, take the status of those findings from the tools and cite them; still evaluate whether each granted `write` scope is needed by the job, which the tools cannot judge.
