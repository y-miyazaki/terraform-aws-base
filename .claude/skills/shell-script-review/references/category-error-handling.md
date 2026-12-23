# Error Handling (ERR)

**ERR-01 (SHOULD): Trap EXIT/ERR/INT/TERM when cleanup is required**

Check: Are trap handlers set for EXIT, ERR, INT, TERM when the script creates temporary resources or must clean up on interrupt?
Why: Missing traps prevent cleanup, causing resource leaks and temporary file remnants
Fix: Set `trap 'cleanup' EXIT ERR`, implement cleanup function

**ERR-02 (SHOULD): Check exit codes; avoid blanket || true**

Check: Are command exit codes properly checked without overusing `|| true`?
Why: Not checking exit codes or overusing `|| true` prevents failure detection, causing silent failures
Fix: Check `$?`, use `|| error_exit`, apply proper error handling

**ERR-03 (SHOULD): Errors include enough context to locate the failure**

Check: Read every message printed on a failure path (`echo`/`printf` to stderr, log or die helpers, before a non-zero `exit` or `return`). Does each one name the failing object (file or path, command, host or remote target, the value or count that was rejected) so a reader can locate the failure without rerunning? A generic message such as "failed" or "error occurred" that names no object is a finding, even when the script otherwise exits correctly
Why: Unclear messages make debugging difficult, delay problem identification, confuse users
Fix: Put the variables that identify the failing object into the message (for example `"Error: copy of ${src} to ${dest} failed"`), and add `"${BASH_SOURCE}:${LINENO}"` when helpful

**ERR-04 (SHOULD): Clean up temps/processes/locks on exit**

Check: Does cleanup release temporary files, background processes, and locks?
Why: Missing cleanup causes disk leaks, process leaks, deadlocks
Fix: Implement cleanup function, set trap, ensure resource release

**ERR-05 (SHOULD): Use set +e / set -e explicitly for tolerated failures**

Check: Is `set +e` / `set -e` explicitly used for acceptable errors instead of opaque `|| true`?
Why: Overusing `|| true` in `set -e` context reduces readability and obscures intent
Fix: Use `set +e; command; set -e`, explicitly document error tolerance
