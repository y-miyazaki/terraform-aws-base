# Dependency PR Merge Checklist

## Scope (SCOPE)

- SCOPE-01 (MUST): The PR author is the Renovate app (`app/renovate`) or the bot account the repository runs Renovate as; a branch name, label or title that looks like Renovate does not count. Every other PR is out of scope, including chore PRs of other bots
- SCOPE-02 (MUST): The branch is in the target repository and the PR is not a draft

## Mechanical Checks (GATE)

- GATE-01 (MUST): Every workflow run, check run and commit status of the head has finished; each concluded success, neutral or skipped, and at least one check run or commit status succeeded. `scripts/merge.sh` refuses otherwise, but it sees only what the forge has already created. While the only refusal is an unfinished run, check or status (an approval can start new workflow runs), run the script again within the wait limit instead of deciding. On a head pushed a moment ago the checks may not have started: wait until every check that ran on the previous head is present on the new one. A PR without checks is held
- GATE-02 (MUST): No commit comes from a person
- GATE-03 (MUST): No major update, judged from the old and new versions in the diff, including any one member of a grouped PR. Report it for the user to decide, and never merge or automerge it
- GATE-04 (MUST): No update that a consumer hold rule forbids
- GATE-05 (MUST): No change to CODEOWNERS, branch protection, agent settings, workflow permissions or triggers, secrets handling, or executed scripts. The version, digest or checksum value that the update itself replaces is not such a change, wherever it sits

## Merge (MERGE)

- MERGE-01 (MUST): The merged head is the reviewed head: merge only with `scripts/merge.sh <number> <reviewed sha> <method> --repo <owner/repo>`, never with the forge's merge command. The script merges that commit and nothing newer, after reading SCOPE, GATE-01, MERGE-02 and MERGE-03 again from the forge; a refusal holds the PR with the script's reason, unless GATE-01, MERGE-02 or MERGE-03 says to wait. With `--dry-run` it only checks, which is the one form `survey` may run. An approval names the same SHA (`commit_id` of the create-review API: `gh api repos/{owner}/{repo}/pulls/<number>/reviews -f event=APPROVE -f commit_id=<sha>`), because `gh pr review --approve` approves whatever the head is at that moment
- MERGE-02 (MUST): The PR merges without bypassing any protection, and now, not later: the script refuses a PR the forge does not report as clean. While the forge still reports mergeability as unknown, run the script again within the wait limit instead of deciding. A PR that only lacks a required approval, in a run without `approve`, is held with that reason
- MERGE-03 (MUST): The head contains the tip of the base branch, so the checks ran on what the merge produces. Otherwise, unless the PR body says Renovate rebases whenever the PR is behind the base branch, tick the rebase/retry checkbox in the PR body (change nothing else in the body; never update the branch yourself, a commit that is not Renovate's fails GATE-02), then wait for a Renovate head that contains the base tip and for its checks to finish. Waiting costs nothing, so wait up to the limit before holding the PR
