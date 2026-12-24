# Path Scope

## How scope is resolved

| Context                                         | Allowlist                                                | Denylist                                                            |
| ----------------------------------------------- | -------------------------------------------------------- | ------------------------------------------------------------------- |
| **Interactive** — no path constraints in prompt | **Unrestricted**                                         | **None from skill** — follow repository security instructions       |
| **Interactive** — user `allowlist` / `denylist` | User allowlist globs only                                | User denylist globs                                                 |
| **Automation** — `## Constraints`               | `Allowed paths: …` when the caller supplies an allowlist | Caller denylist — enforced by the automation checker (may be empty) |

Skills do **not** ship a repository-wide default denylist.

Do **not** treat automation-only allowlist examples as interactive scope. See [category-automation-envelope.md](category-automation-envelope.md) on the automation path.

Do not edit paths that appear to hold secrets (environment files, credential stores, private keys) even when no denylist is set — follow repository security instructions.

Batch behavior (survey all / apply all / do not expand beyond resolved scope): [category-contract.md](category-contract.md).
