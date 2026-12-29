# Judgment Beyond CI

CI shows that what it runs still passes. It does not show how behavior changes for tools, settings or generated code that no test exercises. Judge that part here.

## What to Read

- Official release notes and changelog of the updated dependency for every version after the current one, up to the new one. Notes of the dependencies it bumps internally are read only when its own notes point to a breaking change there. When the updated dependency only wraps or mirrors another project and its notes point there, that project's notes are the ones to read
- Migration guide, when the project ships one (breaking changes are not always in the release notes)
- Published security advisories and compromise reports for the new version
- For a pinned commit SHA or checksum: the value published for that release

## How to Read

- Read public upstream sources as ordinary web pages with the web fetch or browser tool, for example `https://github.com/<owner>/<repo>/releases/tag/<tag>`, the changelog file page, `https://github.com/<owner>/<repo>/security/advisories` or the project's documentation site
- Never read them with `gh` (`gh release view`, `gh api repos/<upstream>/...`) or `api.github.com`: in a scheduled or sandboxed run the token often covers only the target repository, so a public upstream returns 403
- Use `gh` for the target repository (PRs, diffs, checks, merges) and for an upstream that is not public

## Hold When

| Finding                                                                           | Why CI misses it                         |
| --------------------------------------------------------------------------------- | ---------------------------------------- |
| Breaking change in an API, CLI, config or generated code                          | The affected path may have no test       |
| Changed default or permission                                                     | Behavior changes without a failing check |
| Deprecation or removal of something the repository or consumers use               | It breaks in a later update              |
| New hook, network access or telemetry in an agent or editor plugin                | It runs outside CI                       |
| Advisory or compromise report that covers the new version and not the current one | CI does not check provenance             |
| SHA or checksum differs from the published one                                    | The pin may not be the release           |
| A source above cannot be read                                                     | The result is unknown, not safe          |

A repository shared as a base for others is judged by what its consumers would receive, not only by what its own CI runs.

An advisory that already covers the current version is not a reason to hold: the update does not add the exposure. Name it in the report.

Record, for each PR, what was read and what was not.
