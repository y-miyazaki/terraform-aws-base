# Debt Taxonomy

Classify every finding with **category**, **severity**, and optional **nature**.
Rules below map to public standards — do not invent private taxonomies.

## Sources (canonical)

| Topic                         | Source                                                                                                                                     | Use for                                                                                           |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------- |
| Debt metaphor / nature        | [Martin Fowler — Technical Debt Quadrant](https://martinfowler.com/bliki/TechnicalDebtQuadrant.html)                                       | `nature` labels                                                                                   |
| Code review axes              | [Google eng-practices — What to look for](https://google.github.io/eng-practices/review/reviewer/looking-for.html)                         | `code_quality`, `test_gap`, `architecture`                                                        |
| Software qualities + severity | [SonarQube — Clean Code / software qualities](https://docs.sonarsource.com/sonarqube-server/latest/core-concepts/clean-code/introduction/) | severity scale; quality **labels** only — not an input source; do not import Sonar/linter results |
| Dependency versioning         | [Semantic Versioning](https://semver.org/)                                                                                                 | `dependency_version`                                                                              |
| Documentation form            | [Diátaxis](https://diataxis.fr/)                                                                                                           | `documentation`                                                                                   |
| Hotspots (churn as interest)  | [CodeScene — Hotspots](https://codescene.io/docs/guides/technical/hotspots.html)                                                           | reading churn `hotspots[]`                                                                        |

## Categories

Assign exactly one primary `category` per finding:

| Category             | Include when                                                                                                                                                                                                      | Exclude / send elsewhere                                                        |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| `code_quality`       | Maintainability debt from detect facts (markers, churn hotspots) plus ±30-line context — duplicated logic, brittle structure, actionable marker text (Google Complexity/Naming; Sonar Maintainability **labels**) | Linter/SAST metric restatement; one-off style nits without evidence → Dismissed |
| `test_gap`           | Missing or weak tests for changed/critical paths (Google Tests)                                                                                                                                                   | Flaky CI infrastructure repair → ci-sweeper                                     |
| `architecture`       | Wrong boundary, premature abstraction, deliberate shortcut that blocks change (Google Design; Fowler deliberate debt)                                                                                             | Local tidy-ups without design impact → `code_quality`                           |
| `dependency_version` | Version lock, version promiscuity, EOL / unsupported major, pin drift that blocks safe upgrades (SemVer)                                                                                                          | Security CVE remediation PRs → security-advisory / human                        |
| `documentation`      | Wrong Diátaxis form, stale paths, missing required docs type, broken cross-refs                                                                                                                                   | Doc-only drift repair → docs-updater when that skill owns doc sync              |
| `security`           | Authz gaps, secret-handling smells, unsafe defaults (Sonar Security) — **report only**                                                                                                                            | Exploit writing, credential rotation, production incident response              |
| `operational`        | Fragile scripts, missing runbooks, non-reproducible tooling, tracked build artifacts (`tracked_artifact`) that bloat history and block review                                                                     | Routine changelog / CI repair → changelog or ci-sweeper                         |

## Severity

Align with Sonar software-quality severity names; map into report sections:

| Severity (Sonar) | Report section | Rule of thumb                                                                        |
| ---------------- | -------------- | ------------------------------------------------------------------------------------ |
| Blocker          | Critical       | Likely severe unintended consequences (crash, data loss, auth bypass) if left unpaid |
| High             | High-Priority  | High impact; clear remediation path; fix soon                                        |
| Medium / Low     | Watch          | Real debt but weak urgency, needs human judgment, or incomplete evidence             |
| Info             | Dismissed      | Not debt: fixture or example text, placeholder, automated churn                      |

## Hotspots

Churn is the interest rate, not the debt: a file that changes often makes any debt in it expensive. For each `hotspots[]` entry, read the file and classify what you find there:

| What the file shows                                                                                                                     | Classification                                                  |
| --------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| A cost in the code: mixed responsibilities in a large file, logic duplicated across three or more sites, no tests for a high-churn path | `code_quality`, `architecture`, or `test_gap` finding citing it |
| Source with no such cost found (churn alone is not debt)                                                                                | Dismissed                                                       |
| Lockfile, generated or vendored file, or churn from uniform automated updates (version or pin bumps across many files)                  | Dismissed                                                       |

Why: churn alone ranks bot-updated lockfiles and workflow pins first, which says nothing about cost; the debt is where churn meets code that is hard to change.

## Nature (optional, Fowler quadrant)

When evidence supports it, add `nature`:

| Nature                 | Meaning                                                  |
| ---------------------- | -------------------------------------------------------- |
| `prudent-deliberate`   | Conscious trade-off for delivery; plan exists to repay   |
| `reckless-deliberate`  | Knew better; chose quick-and-dirty without repay plan    |
| `reckless-inadvertent` | Unaware of good practice; accidental mess                |
| `prudent-inadvertent`  | Clean at ship time; later learning shows a better design |

Omit `nature` when the signal does not support a confident label.

Assign `nature` only when **narrative evidence** is visible in context (comment/snippet text, ADR, explicit trade-off note) — not from aggregate metrics alone.

| Evidence                                                 | Typical action               |
| -------------------------------------------------------- | ---------------------------- |
| `hack` / `fixme` snippet states intent or repay plan     | Set matching Fowler `nature` |
| `eol_hint`, `pin_drift`, churn hotspot without narrative | Omit `nature`                |

## Detect vs lint

Detect covers mechanical facts observable without linters: dependency manifests, docs links/staleness, git churn, and code markers. Do **not** run or restate linter or SAST findings (complexity scores, style, unused code, naming nits).

Use `code_quality` only when detect supplies a fact (marker or churn hotspot) and reading source context shows maintainability debt that markers/churn surface holistically — not to duplicate an existing linter report.

Markers may appear in reports — usually **Watch** unless evidence shows **systemic** impact (same marker theme or debt pattern across multiple core files, packages, or architectural boundaries).

## Out of scope

Do not recommend new-technology or tool migration playbooks. Report EOL/deprecation **facts** from detect (`eol_hint`, `stale_doc`) only; do not propose replacement stacks or rewrite plans.

## Category decision order

Use this order as a **tie-breaker** when one finding could fit multiple categories. Emit **separate findings** when detect supplies distinct signals (e.g. `eol_hint` and missing tests on the same module).

Prefer categories backed by core detect sensors (`dependency_version`, `documentation`) over context-inferred ones (`test_gap`, `architecture`) when both apply to the same finding.

1. Security-adjacent with blocker/high impact → `security` + Critical/High-Priority
2. Dependency/EOL/version-range hell → `dependency_version`
3. Missing/wrong/stale docs (Diátaxis or broken refs) → `documentation`
4. Missing/weak tests as the primary gap → `test_gap`
5. Boundary / system-shape issue → `architecture`
6. Local maintainability/complexity/naming → `code_quality`
7. Tooling/runbook fragility → `operational`
8. Else → Watch or Dismissed per severity rules
