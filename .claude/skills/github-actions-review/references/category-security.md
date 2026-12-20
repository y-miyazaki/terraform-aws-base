# Security (SEC)

**SEC-01 (MUST): Reference secrets only via secrets.\*; never echo them**

Check: Are secrets referenced only via `${{ secrets.NAME }}` and never printed to logs, artifacts, or step outputs?
Why: Improper secret handling (direct `${{ secrets.* }}` output, log echo, etc.) causes leaks via logs/artifacts
Fix: Use only `${{ secrets.NAME }}`, prohibit log output, mask when necessary

**SEC-02 (MUST): Restrict pull_request_target on fork PRs**

Check: Are fork PR restrictions in place when using `pull_request_target`?
Why: `pull_request_target` runs with write permissions and access to secrets in the context of the base repository, allowing malicious fork PRs to exfiltrate secrets or modify repository contents
Fix: Use `pull_request` for fork PRs, or implement conditional access restrictions

**SEC-03 (SHOULD): Mask sensitive values in logs (::add-mask / setSecret)**

Check: Are sensitive values masked with `::add-mask::` or `core.setSecret()`?
Why: Sensitive value log exposure risks information leaks
Fix: Mask logs with `core.setSecret()`/`::add-mask::`

**SEC-04 (SHOULD): Validate/sanitize env inputs before use**

Check: Are environment variable inputs validated and sanitized, and are PR titles, bodies, branch names, or `workflow_dispatch` inputs kept out of direct `${{ }}` interpolation into `run:` scripts?
Why: Unvalidated environment variable inputs risk injection, information leaks
Fix: Validate and sanitize inputs, prohibit direct shell passing of PR values
Note: `zizmor` reports template injection of `${{ }}` expressions into `run:`. When validation output is supplied, take the status of those findings from zizmor and cite it; still evaluate untrusted values that reach the shell through other paths. Apply only to untrusted (external) inputs — values from PR titles/bodies, issue comments, branch names, or user-controlled workflow_dispatch inputs. Internally generated values (step outputs from prior controlled steps in the same workflow) are trusted and do not require sanitization.

**SEC-05 (SHOULD): Public repos gate privileged steps on private/trusted context**

Check: Do public repositories have conditional branches like `github.event.repository.private`?
Why: Public repositories allow anyone to fork and submit PRs, potentially exposing secrets or triggering unintended workflows without proper access controls
Fix: Add conditional branches with `github.event.repository.private`, restrict usage

**SEC-06 (SHOULD): Validate values before writing to GITHUB_ENV / GITHUB_OUTPUT**

Check: Is a value that can contain external or secret-store text (SSM, Secrets Manager, inputs) checked for newlines before it is written to `GITHUB_ENV` or `GITHUB_OUTPUT`, and before `::add-mask::` is echoed?
Why: A newline starts a new entry, so a crafted value injects variables or outputs, and a value echoed to stdout is parsed line by line as runner commands.
Fix: Reject values containing a newline first, then `::add-mask::`, then write the entry.

**SEC-07 (SHOULD): Verify cached binaries and archives on every use**

Check: Is a downloaded binary, JAR, or archive checksum-verified on every run, including a cache hit?
Why: A verification that runs only on a cache miss trusts whatever the cache restores; a poisoned or stale entry then executes unchecked.
Fix: Cache the downloaded asset, run `sha256sum -c` against the pinned checksum before each use, then unpack or execute it.
