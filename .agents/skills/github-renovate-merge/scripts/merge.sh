#!/bin/bash
#######################################
# Description: Merge one Renovate pull request at a reviewed commit, after
#   re-checking the mechanical merge conditions
#
# Usage: ./merge.sh <PR_NUMBER> <HEAD_SHA> <MERGE_METHOD> [--repo OWNER/REPO] [--dry-run]
#   --repo       Repository in owner/repo format (default: the repository of the working directory)
#   --dry-run    Run every check and print the result without merging
#   -h, --help   Display this help message
#
# Arguments:
#   PR_NUMBER      Pull request number
#   HEAD_SHA       Full commit SHA that was reviewed
#   MERGE_METHOD   squash, merge or rebase
#
# Examples:
#   ./merge.sh 81 0123456789abcdef0123456789abcdef01234567 squash
#   ./merge.sh 81 0123456789abcdef0123456789abcdef01234567 squash --repo owner/repo --dry-run
#
# Output:
# - JSON object with merged, number and sha (the merge commit; the reviewed
#   commit with --dry-run, which also sets dry_run)
#
# Design Rules:
# - The caller supplies only the PR, the reviewed commit and the merge method;
#   every condition is read again from the forge, never taken from the caller
# - RENOVATE_AUTHOR is set by the repository's environment, never from PR text;
#   the author must also be a bot account, so it cannot name a person
# - Refuse unless the PR is open, not a draft, authored by Renovate, in the
#   target repository, at the reviewed commit, reported clean by the forge,
#   passing every check with at least one success, without an unfinished or
#   failed workflow run, and not behind its base
# - Refuse on anything that cannot be read (fail closed)
# - REST only: the merge names the reviewed commit, so a head that moved is
#   refused by the forge as well
# - The only write is the merge; never approve, comment or update a branch
# - Exit 0 on a merge or a passing dry run; 1 on a refusal, with the reason on stderr
#
# Dependencies:
# - bash (POSIX bash, /bin/bash)
# - gh
# - jq
#
# Environment:
#   GH_TOKEN / GITHUB_TOKEN   Token that may merge pull requests and read checks,
#                             commit statuses and Actions workflow runs (used by gh)
#   RENOVATE_AUTHOR           Bot login Renovate opens pull requests as (default: renovate[bot])
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

#######################################
# Global variables
#######################################
# API_REPO: REST path prefix of the repository; gh fills the placeholders from the working directory
API_REPO="repos/{owner}/{repo}"
# BASE_REF: Base branch of the pull request (set by check_pull)
BASE_REF=""
# DRY_RUN: true to run the checks without merging
DRY_RUN="false"
# HEAD_SHA: Reviewed commit, 40 hexadecimal characters
HEAD_SHA=""
# MERGE_METHOD: squash, merge or rebase
MERGE_METHOD=""
# PR_NUMBER: Pull request number
PR_NUMBER=""
# RENOVATE_AUTHOR: Login a pull request must be opened by
RENOVATE_AUTHOR="${RENOVATE_AUTHOR:-renovate[bot]}"

#######################################
# Display usage information
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Usage text on STDOUT
#
# Returns:
#   None
#######################################
function show_usage {
    cat << 'EOF'
Usage: merge.sh <PR_NUMBER> <HEAD_SHA> <MERGE_METHOD> [--repo OWNER/REPO] [--dry-run]

Merge one Renovate pull request at a reviewed commit after re-checking
that it is open, by Renovate, at that commit, clean, green and not behind
its base branch.

Options:
  --repo OWNER/REPO   Repository (default: the repository of the working directory)
  --dry-run           Run every check and print the result without merging
  -h, --help          Display this help message

Examples:
  merge.sh 81 0123456789abcdef0123456789abcdef01234567 squash
  merge.sh 81 0123456789abcdef0123456789abcdef01234567 squash --repo owner/repo --dry-run
EOF
}

#######################################
# Parse and validate command line arguments
# Globals:
#   API_REPO - written when --repo is given
#   DRY_RUN - written
#   HEAD_SHA - written
#   MERGE_METHOD - written
#   PR_NUMBER - written
#
# Arguments:
#   $@ - command line arguments
#
# Outputs:
#   Usage text on STDOUT for --help
#
# Returns:
#   Exits 0 for --help, 1 on an invalid argument
#######################################
function parse_arguments {
    local -a positional=()
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                show_usage
                exit 0
                ;;
            --dry-run)
                DRY_RUN="true"
                shift
                ;;
            --repo)
                [[ ${2:-} =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || refuse "--repo needs OWNER/REPO"
                API_REPO="repos/$2"
                shift 2
                ;;
            -*)
                refuse "unknown option: $1"
                ;;
            *)
                positional+=("$1")
                shift
                ;;
        esac
    done
    [[ ${#positional[@]} -eq 3 ]] || refuse "expected <PR_NUMBER> <HEAD_SHA> <MERGE_METHOD>"
    PR_NUMBER="${positional[0]}"
    HEAD_SHA="${positional[1]}"
    MERGE_METHOD="${positional[2]}"
    [[ ${PR_NUMBER} =~ ^[1-9][0-9]*$ ]] || refuse "PR_NUMBER is not a number: ${PR_NUMBER}"
    [[ ${HEAD_SHA} =~ ^[0-9a-f]{40}$ ]] || refuse "HEAD_SHA is not a full commit SHA: ${HEAD_SHA}"
    [[ ${MERGE_METHOD} =~ ^(squash|merge|rebase)$ ]] || refuse "MERGE_METHOD is not squash, merge or rebase: ${MERGE_METHOD}"
}

#######################################
# Refuse unless every workflow run, check run and commit status of the reviewed
# commit has passed and at least one check run or commit status succeeded
# Globals:
#   API_REPO - read
#   HEAD_SHA - read
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits 1 when a workflow run or check is unfinished or failed, or no check succeeded
#######################################
function check_checks {
    local workflows runs statuses reason
    # Read first: once every workflow run has finished, the check runs read next are complete.
    workflows="$(gh api --paginate "${API_REPO}/actions/runs?head_sha=${HEAD_SHA}&per_page=100")" || refuse "cannot read the workflow runs of ${HEAD_SHA}"
    runs="$(gh api --paginate "${API_REPO}/commits/${HEAD_SHA}/check-runs?per_page=100")" || refuse "cannot read the check runs of ${HEAD_SHA}"
    statuses="$(gh api --paginate "${API_REPO}/commits/${HEAD_SHA}/status?per_page=100")" || refuse "cannot read the commit statuses of ${HEAD_SHA}"
    # Each response is parsed on its own: a page that is missing or has another shape fails the step.
    workflows="$(jq -s 'if length == 0 then error("empty") else [.[].workflow_runs[] | {name: "workflow \(.name)", result: (if .status == "completed" then .conclusion else .status end)}] end' <<< "${workflows}")" || refuse "cannot parse the workflow runs of ${HEAD_SHA}"
    runs="$(jq -s 'if length == 0 then error("empty") else [.[].check_runs[] | {name, result: (if .status == "completed" then .conclusion else .status end)}] end' <<< "${runs}")" || refuse "cannot parse the check runs of ${HEAD_SHA}"
    statuses="$(jq -s 'if length == 0 then error("empty") else [.[].statuses[] | {name: .context, result: .state}] end' <<< "${statuses}")" || refuse "cannot parse the commit statuses of ${HEAD_SHA}"
    reason="$(jq -rn --argjson workflows "${workflows}" --argjson runs "${runs}" --argjson statuses "${statuses}" '
        ($runs + $statuses) as $all
        | ($workflows + $all | map(select(.result != "success" and .result != "neutral" and .result != "skipped") | "\(.name) is \(.result)")) as $bad
        | if ($bad | length) > 0 then "checks have not passed: " + ($bad | join(", "))
          elif any($all[]; .result == "success") | not then "no check has succeeded"
          else empty end')" || refuse "cannot parse the checks of ${HEAD_SHA}"
    [[ -z ${reason} ]] || refuse "${reason}"
}

#######################################
# Refuse unless the pull request is an open Renovate pull request of this
# repository at the reviewed commit that the forge reports as clean
# Globals:
#   API_REPO - read
#   BASE_REF - written
#   HEAD_SHA - read
#   PR_NUMBER - read
#   RENOVATE_AUTHOR - read
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits 1 when a condition does not hold
#######################################
function check_pull {
    local pull reason
    pull="$(gh api "${API_REPO}/pulls/${PR_NUMBER}")" || refuse "cannot read PR #${PR_NUMBER}"
    reason="$(jq -r --arg sha "${HEAD_SHA}" --arg author "${RENOVATE_AUTHOR}" '
        if .state != "open" then "PR is \(.state)"
        elif .draft != false then "PR is a draft"
        elif .user.login != $author then "author \(.user.login) is not \($author)"
        elif .user.type != "Bot" then "author \(.user.login) is not a bot account"
        elif .head.repo.full_name != .base.repo.full_name then "head branch is in another repository"
        elif .head.sha != $sha then "head is \(.head.sha), not the reviewed commit"
        elif .mergeable_state == "unknown" then "mergeability is still unknown; run again"
        elif .mergeable_state != "clean" then "merge state is \(.mergeable_state), not clean"
        else empty end' <<< "${pull}")" || refuse "cannot parse PR #${PR_NUMBER}"
    [[ -z ${reason} ]] || refuse "${reason}"
    BASE_REF="$(jq -r '.base.ref' <<< "${pull}")"
}

#######################################
# Refuse unless the reviewed commit contains the tip of the base branch, so
# its checks ran on what the merge produces
# Globals:
#   API_REPO - read
#   BASE_REF - read
#   HEAD_SHA - read
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits 1 when the commit is behind the base branch
#######################################
function check_up_to_date {
    local behind
    behind="$(gh api "${API_REPO}/compare/${BASE_REF}...${HEAD_SHA}?per_page=1" | jq -r '.behind_by')" || refuse "cannot compare ${HEAD_SHA} with ${BASE_REF}"
    [[ ${behind} == "0" ]] || refuse "head is ${behind} commit(s) behind ${BASE_REF}; wait for Renovate to rebase it"
}

#######################################
# Merge the pull request at the reviewed commit, or report a passing dry run
# Globals:
#   API_REPO - read
#   DRY_RUN - read
#   HEAD_SHA - read
#   MERGE_METHOD - read
#   PR_NUMBER - read
#
# Arguments:
#   None
#
# Outputs:
#   JSON result on STDOUT
#
# Returns:
#   Exits 1 when the forge refuses the merge
#######################################
function merge_pull {
    local result
    if [[ ${DRY_RUN} == "true" ]]; then
        jq -cn --argjson number "${PR_NUMBER}" --arg sha "${HEAD_SHA}" '{merged: false, dry_run: true, number: $number, sha: $sha}'
        return 0
    fi
    result="$(gh api --method PUT "${API_REPO}/pulls/${PR_NUMBER}/merge" -f "sha=${HEAD_SHA}" -f "merge_method=${MERGE_METHOD}")" || refuse "the forge refused to merge PR #${PR_NUMBER}"
    jq -c --argjson number "${PR_NUMBER}" '{merged: .merged, number: $number, sha: .sha}' <<< "${result}"
}

#######################################
# Print the reason and stop without merging
# Globals:
#   None
#
# Arguments:
#   $* - reason
#
# Outputs:
#   The reason on STDERR
#
# Returns:
#   Exits 1
#######################################
function refuse {
    echo "refused: $*" >&2
    exit 1
}

#######################################
# Check every condition, then merge
# Globals:
#   None
#
# Arguments:
#   $@ - command line arguments
#
# Outputs:
#   JSON result on STDOUT
#
# Returns:
#   0 on a merge or a passing dry run
#######################################
function main {
    local tool
    for tool in gh jq; do
        command -v "${tool}" > /dev/null || refuse "${tool} is not installed"
    done
    parse_arguments "$@"
    check_pull
    check_checks
    check_up_to_date
    merge_pull
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
