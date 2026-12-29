#!/bin/bash
#######################################
# Description:
#   Detect unreleased changelog-worthy commits for changelog automation.
#
# Usage: ./detect_changelog_commits.sh [--scope all|range] [--since <ref>]
#   --scope    Cursor axis (default: all)
#              all: cap-bounded commits without since-cursor
#              range: git log <ref>..HEAD (requires --since)
#   --since    Git ref for range scope (commit SHA from state cursor (when supplied))
#
# Output:
# - JSON object with changelog_file, changelog_exists, commit_range, commits[], repository, repository_url, compare_url, skip
#
# Design Rules:
# - Include conventional commits (feat:, fix:, chore:, …)
# - Include other explicit prefixed commits (renovate(scope):, chore(deps):, …)
# - Skip subjects without a clear "prefix: description" shape
# - Output structured JSON via shared lib/json.sh
# - Exit 0 on success; fatal errors emit status=error JSON and exit 1
# - Source shared helpers from scripts/lib/all.sh (synced by the repository's skill-lib sync script)
#
# Dependencies:
# - bash (POSIX bash, /bin/bash)
# - git
# - jq
#
# Optional environment:
#   CHANGELOG_FILE            Target changelog path (default: CHANGELOG.md)
#   CHANGELOG_MAX_COMMITS     Max commits for --scope all (default: 100)
#   CHANGELOG_MERGE_COMMITS   Include merge commits when "true" (default: false)
#   CHANGELOG_REPOSITORY      owner/repo override (optional)
#   CHANGELOG_REPOSITORY_URL  Repository web base URL override (optional, no trailing slash)
#   GITHUB_SERVER_URL         Used with GITHUB_REPOSITORY in Actions (auto)
#   GITHUB_REPOSITORY         Used with GITHUB_SERVER_URL in Actions (auto)
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load all-in-one library
# shellcheck source=./lib/all.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/all.sh"

#######################################
# Global variables
#######################################
SCOPE="all"
SINCE_REF=""
COMPARE_URL=""
HEAD_SHA=""
COMMIT_RANGE=""
CHANGELOG_EXISTS="false"
CONVENTIONAL_TYPES="feat fix docs style refactor perf test build ci chore revert"

declare -a COMMITS_JSON=()
declare -a RELEASES_JSON=()

#######################################
# show_usage: Display script usage information
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with code 0
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << 'EOF'
Usage: detect_changelog_commits.sh [--scope all|range] [--since <ref>]

Description:
    Detect unreleased changelog-worthy commits for changelog automation.

Options:
    --scope    Cursor axis (default: all)
               all: cap-bounded commits without since-cursor
               range: git log <ref>..HEAD (requires --since)
    --since    Git ref for range scope (commit SHA from state cursor (when supplied))

Examples:
    ./detect_changelog_commits.sh
    ./detect_changelog_commits.sh --scope range --since abc1234
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Git ref for range scope
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   None
#
# Returns:
#   None (calls output_error on invalid input)
#
# Usage:
#   parse_arguments "$@"
#
#######################################
function parse_arguments {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                show_usage
                ;;
            --scope)
                if [[ $# -lt 2 ]]; then
                    output_error "--scope requires a value"
                fi
                SCOPE="$2"
                shift 2
                ;;
            --since)
                if [[ $# -lt 2 ]]; then
                    output_error "--since requires a value"
                fi
                SINCE_REF="$2"
                shift 2
                ;;
            *)
                output_error "Unknown argument: $1"
                ;;
        esac
    done

    if [[ ${SCOPE} != "all" && ${SCOPE} != "range" ]]; then
        output_error "--scope must be all or range"
    fi

    if [[ ${SCOPE} == "range" && -z ${SINCE_REF} ]]; then
        output_error "--scope range requires --since <ref>"
    fi
}

#######################################
# collect_commits: Collect changelog-worthy commits from git log
#
# Description:
#   Resolve the active git range, scan commit subjects, and populate COMMITS_JSON.
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Range start ref
#   COMMIT_RANGE - Active diff range label
#   CHANGELOG_FILE - Target changelog path
#   CHANGELOG_EXISTS - Whether CHANGELOG_FILE exists
#   CHANGELOG_MERGE_COMMITS - Merge commit inclusion flag
#   COMMITS_JSON - Output array of commit JSON objects
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None (calls output_error on fatal errors)
#
# Usage:
#   collect_commits
#
#######################################
function collect_commits {
    local diff_ref
    local log_args=()
    local sha subject body commit_type scope breaking rest

    if ! git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        output_error "Not a git repository"
    fi

    detect_changelog_exists

    if [[ ${CHANGELOG_MERGE_COMMITS} != "true" ]]; then
        log_args+=(--no-merges)
    fi

    if [[ ${SCOPE} == "range" ]]; then
        # An unreadable ref would list no commits and read as "nothing to do"
        if ! git rev-parse --verify --quiet "${SINCE_REF}^{commit}" > /dev/null; then
            output_error "--since is not a commit in this repository: ${SINCE_REF}"
        fi
        diff_ref="${SINCE_REF}..HEAD"
        COMMIT_RANGE="${diff_ref}"
    else
        diff_ref="HEAD"
        COMMIT_RANGE="HEAD~${CHANGELOG_MAX_COMMITS}..HEAD"
        log_args+=(-n "${CHANGELOG_MAX_COMMITS}")
    fi

    while IFS=$'\t' read -r sha subject body; do
        [[ -z ${sha} ]] && continue
        if ! parse_commit_subject "${subject}" commit_type scope breaking rest; then
            continue
        fi
        if is_loop_maintenance_commit "${commit_type}" "${scope}" "${rest}"; then
            continue
        fi
        if grep -qE '^BREAKING[ -]CHANGE:' <<< "${body}"; then
            breaking="true"
        fi

        COMMITS_JSON+=("$(commit_object_json "${sha}" "${commit_type}" "${scope}" "${breaking}" "${rest}")")
    done < <(git log "${log_args[@]}" "${diff_ref}" --pretty=format:'%H%x09%s%x09%b%n' 2> /dev/null || true)

    HEAD_SHA="$(git rev-parse HEAD 2> /dev/null || true)"
}

#######################################
# collect_releases: Build RELEASES_JSON from tags and undocumented versions
#
# Globals:
#   CHANGELOG_FILE - Target changelog path
#   COMMITS_JSON - Collected commits (used for pin grouping)
#   RELEASES_JSON - Output release objects
#   SINCE_REF - Range start ref
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
#######################################
function collect_releases {
    local -A version_tags=()
    local -A version_dates=()
    local -A version_tag_shas=()
    local -A version_commit_lists=()
    local tag tag_sha release_date version commit_json sha subject commit_shas oldest_documented

    detect_changelog_exists
    oldest_documented="$(oldest_documented_version)"

    while IFS= read -r tag; do
        [[ -z ${tag} ]] && continue
        [[ ${tag} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
        version="${tag#v}"
        version_documented_in_changelog "${version}" && continue
        version_older_than_changelog "${version}" "${oldest_documented}" && continue
        tag_sha="$(git rev-parse "${tag}^{commit}" 2> /dev/null || true)"
        [[ -z ${tag_sha} ]] && continue
        if [[ ${SCOPE} == "range" ]]; then
            if ! git merge-base --is-ancestor "${SINCE_REF}" "${tag_sha}" 2> /dev/null; then
                continue
            fi
            if git merge-base --is-ancestor "${tag_sha}" "${SINCE_REF}" 2> /dev/null \
                && [[ "$(git rev-parse "${SINCE_REF}")" == "${tag_sha}" ]]; then
                continue
            fi
        fi
        release_date="$(git log -1 --format=%aI "${tag_sha}" 2> /dev/null | cut -dT -f1)"
        version_tags["${version}"]="${tag}"
        version_tag_shas["${version}"]="${tag_sha}"
        version_dates["${version}"]="${release_date}"
    done < <(git tag -l 'v[0-9]*.[0-9]*.[0-9]*' --sort=-creatordate 2> /dev/null || true)

    for commit_json in "${COMMITS_JSON[@]}"; do
        sha="$(jq -r '.sha' <<< "${commit_json}")"
        subject="$(jq -r '.subject' <<< "${commit_json}")"
        version="$(extract_release_version_from_subject "${subject}" || true)"
        [[ -z ${version} ]] && continue
        version_documented_in_changelog "${version}" && continue
        version_older_than_changelog "${version}" "${oldest_documented}" && continue
        if [[ -z ${version_commit_lists["${version}"]+x} ]]; then
            version_commit_lists["${version}"]="\"${sha}\""
        else
            version_commit_lists["${version}"]+=",\"${sha}\""
        fi
        if [[ -z ${version_dates["${version}"]+x} ]]; then
            version_dates["${version}"]="$(git log -1 --format=%aI "${sha}" 2> /dev/null | cut -dT -f1)"
        fi
        if [[ -z ${version_tags["${version}"]+x} ]]; then
            version_tags["${version}"]="v${version}"
            version_tag_shas["${version}"]="${sha}"
        fi
    done

    for version in "${!version_tags[@]}"; do
        commit_shas="$(release_commit_shas_json \
            "${version}" \
            "${version_tag_shas["${version}"]}" \
            "${version_commit_lists["${version}"]:-}")"
        RELEASES_JSON+=("$(release_object_json \
            "${version}" \
            "${version_tags["${version}"]}" \
            "${version_tag_shas["${version}"]}" \
            "${version_dates["${version}"]}" \
            "${commit_shas}")")
    done
}

#######################################
# commit_in_tag_release_range: Return 0 when a commit belongs to a tag release range
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Range start ref for range scope
#
# Arguments:
#   $1 - Commit SHA
#   $2 - Tag anchor commit SHA
#   $3 - Previous release tag commit SHA (optional)
#
# Outputs:
#   None
#
# Returns:
#   0 when the commit is in the release range, 1 otherwise
#
#######################################
function commit_in_tag_release_range {
    local sha="$1"
    local tag_sha="$2"
    local prev_tag_sha="${3:-}"

    git merge-base --is-ancestor "${sha}" "${tag_sha}" 2> /dev/null || return 1
    # Already part of the previous release: not new in this one
    if [[ -n ${prev_tag_sha} ]] && git merge-base --is-ancestor "${sha}" "${prev_tag_sha}" 2> /dev/null; then
        return 1
    fi
    if [[ ${SCOPE} == "range" && -n ${SINCE_REF} ]]; then
        git merge-base --is-ancestor "${SINCE_REF}" "${sha}" 2> /dev/null || return 1
        [[ "$(git rev-parse "${SINCE_REF}")" == "${sha}" ]] && return 1
    fi
    return 0
}

#######################################
# commit_object_json: Build one commit object as JSON
#
# Globals:
#   None
#
# Arguments:
#   $1 - Commit SHA
#   $2 - Commit type prefix
#   $3 - Optional scope
#   $4 - Breaking flag (true|false)
#   $5 - Subject text after the prefix
#
# Outputs:
#   JSON object to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   commit_object_json "${sha}" "${commit_type}" "${scope}" "${breaking}" "${rest}"
#
#######################################
function commit_object_json {
    json_object \
        sha "$1" \
        type "$2" \
        scope "$3" \
        breaking "$4" \
        subject "$5"
}

#######################################
# configure_detect_environment: Normalize domain env into globals once at startup
#
# Globals:
#   CHANGELOG_FILE - Target changelog path
#   CHANGELOG_MAX_COMMITS - Max commits for --scope all
#   CHANGELOG_MERGE_COMMITS - Include merge commits when "true"
#   REPOSITORY - owner/repo override
#   REPOSITORY_URL - Repository web base URL override
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   configure_detect_environment
#
#######################################
function configure_detect_environment {
    CHANGELOG_FILE="${CHANGELOG_FILE:-CHANGELOG.md}"
    CHANGELOG_FILE="${CHANGELOG_FILE#./}"
    CHANGELOG_MAX_COMMITS="${CHANGELOG_MAX_COMMITS:-100}"
    CHANGELOG_MERGE_COMMITS="${CHANGELOG_MERGE_COMMITS:-false}"
    REPOSITORY="${CHANGELOG_REPOSITORY:-}"
    REPOSITORY_URL="${CHANGELOG_REPOSITORY_URL:-}"
}

#######################################
# output_error: Print structured JSON error and exit
#
# Globals:
#   CHANGELOG_FILE - Path to inspect
#   CHANGELOG_EXISTS - Set to true when the file exists
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   detect_changelog_exists
#
#######################################
function detect_changelog_exists {
    if [[ -f ${CHANGELOG_FILE} ]]; then
        CHANGELOG_EXISTS="true"
    fi
}

#######################################
# ensure_dependencies: Fail with detect error JSON when tools are missing
#
# Globals:
#   None
#
# Arguments:
#   $@ - Required tools/commands
#
# Outputs:
#   None
#
# Returns:
#   None (calls output_error on missing dependencies)
#
# Usage:
#   ensure_dependencies bash git jq
#
#######################################
function ensure_dependencies {
    local -a missing_tools=()
    local tool

    while IFS= read -r tool; do
        if [[ -n ${tool} ]]; then
            missing_tools+=("${tool}")
        fi
    done < <(validate_dependencies "$@" || true)

    if [[ ${#missing_tools[@]} -gt 0 ]]; then
        output_error "Missing required tools: ${missing_tools[*]}. Please install them and ensure they are in PATH."
    fi
}

#######################################
# extract_release_version_from_subject: Parse semver from pin/finalize subjects
#
# Globals:
#   None
#
# Arguments:
#   $1 - Commit subject text after prefix
#
# Outputs:
#   version on stdout when matched
#
# Returns:
#   0 on success, 1 otherwise
#
#######################################
function extract_release_version_from_subject {
    local subject="$1"

    if [[ ! ${subject} =~ ^([Pp]in|[Ff]inalize|[Aa]lign)[[:space:]] ]]; then
        return 1
    fi
    if [[ ${subject} =~ v?([0-9]+\.[0-9]+\.[0-9]+) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    fi
    return 1
}

#######################################
# get_repository_from_git: Resolve owner/repo from origin remote URL
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   owner/repo on stdout when detected
#
# Returns:
#   0 on success, 1 otherwise
#
#######################################
function get_repository_from_git {
    local remote_url

    if ! git remote get-url origin &> /dev/null; then
        return 1
    fi

    remote_url="$(git remote get-url origin)"
    if [[ ${remote_url} =~ github\.com[:/]([^/]+)/(.+?)(\.git)?$ ]]; then
        printf '%s/%s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]%.git}"
        return 0
    fi

    return 1
}

#######################################
# is_conventional_type: Check whether a type is a conventional commit prefix
#
# Globals:
#   CONVENTIONAL_TYPES - Allowed conventional type list
#
# Arguments:
#   $1 - Commit type prefix
#
# Outputs:
#   None
#
# Returns:
#   0 if conventional, 1 otherwise
#
# Usage:
#   if is_conventional_type "${commit_type}"; then ...
#
#######################################
function is_conventional_type {
    local commit_type="$1"
    local allowed

    for allowed in ${CONVENTIONAL_TYPES}; do
        [[ ${commit_type} == "${allowed}" ]] && return 0
    done
    return 1
}

#######################################
# is_loop_maintenance_commit: Return 0 for changelog automation commits
#
# Description:
#   Skip commits produced by this automation so they are not re-ingested on the next scan.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Parsed commit type
#   $2 - Parsed commit scope
#   $3 - Subject text after the prefix
#
# Outputs:
#   None
#
# Returns:
#   0 when the commit should be skipped, 1 otherwise
#
# Usage:
#   if is_loop_maintenance_commit "${commit_type}" "${scope}" "${rest}"; then continue; fi
#
#######################################
function is_loop_maintenance_commit {
    local commit_type="$1"
    local scope="$2"
    local subject="$3"

    # A squash merge appends " (#N)" to the subject; match the maintenance subjects without it
    if [[ ${subject} =~ ^(.*)\ \(#[0-9]+\)$ ]]; then
        subject="${BASH_REMATCH[1]}"
    fi

    if [[ ${commit_type} == "chore" && ${scope} == "changelog" ]]; then
        return 0
    fi
    if [[ ${commit_type} == "chore" && ${scope} == "loop" ]]; then
        case "${subject}" in
            "append run log [skip ci]" | "update state [skip ci]" | \
                "promote state for PR #"* | "clear_pending state for PR #"*)
                return 0
                ;;
        esac
    fi
    if [[ ${subject} == *"(loop-changelog)"* ]]; then
        return 0
    fi
    return 1
}

#######################################
# output_error: Print structured JSON error and exit
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Range start ref
#   CHANGELOG_FILE - Target changelog path
#   CHANGELOG_EXISTS - Whether CHANGELOG_FILE exists
#   COMMIT_RANGE - Active diff range label
#
# Arguments:
#   $1 - Error message
#
# Outputs:
#   None
#
# Returns:
#   Exits with code 1 after emitting error JSON
#
# Usage:
#   output_error "Not a git repository"
#
#######################################
function output_error {
    local message="$1"

    if ! command -v jq &> /dev/null; then
        json_emit_minimal_error "${message}"
        exit 1
    fi

    resolve_repository_context
    resolve_compare_url
    json_object \
        status "error" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        changelog_file "${CHANGELOG_FILE}" \
        changelog_exists "${CHANGELOG_EXISTS}" \
        commit_range "${COMMIT_RANGE}" \
        repository "${REPOSITORY}" \
        repository_url "${REPOSITORY_URL}" \
        compare_url "${COMPARE_URL}" \
        skip "true" \
        commits "[]" \
        releases "[]" \
        message "${message}"
    exit 1
}

#######################################
# output_json: Print structured JSON result using lib/json.sh helpers
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Range start ref
#   CHANGELOG_FILE - Target changelog path
#   CHANGELOG_EXISTS - Whether CHANGELOG_FILE exists
#   COMMIT_RANGE - Active diff range label
#   COMMITS_JSON - Collected commit objects
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   output_json
#
#######################################
function output_json {
    local skip="false"

    if [[ ${#COMMITS_JSON[@]} -eq 0 && ${#RELEASES_JSON[@]} -eq 0 ]]; then
        skip="true"
    fi

    resolve_repository_context
    resolve_compare_url

    json_object \
        status "ok" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        changelog_file "${CHANGELOG_FILE}" \
        changelog_exists "${CHANGELOG_EXISTS}" \
        commit_range "${COMMIT_RANGE}" \
        repository "${REPOSITORY}" \
        repository_url "${REPOSITORY_URL}" \
        compare_url "${COMPARE_URL}" \
        skip "${skip}" \
        commits "$(json_array "${COMMITS_JSON[@]}")" \
        releases "$(json_array "${RELEASES_JSON[@]}")"
}

#######################################
# parse_commit_subject: Parse a changelog-worthy commit subject line
#
# Description:
#   Accept conventional commits and other explicit "prefix(scope): subject" lines.
#
# Globals:
#   CONVENTIONAL_TYPES - Allowed conventional type list
#
# Arguments:
#   $1 - Full commit subject
#   $2 - Nameref for commit type output
#   $3 - Nameref for scope output
#   $4 - Nameref for breaking flag output
#   $5 - Nameref for subject text output
#
# Outputs:
#   None
#
# Returns:
#   0 when parsed, 1 when the subject should be skipped
#
# Usage:
#   parse_commit_subject "${subject}" commit_type scope breaking rest
#
#######################################
function parse_commit_subject {
    local subject="$1"
    # shellcheck disable=SC2034  # nameref output parameters are written by assignment
    local -n out_type="$2"
    local -n out_scope="$3"
    local -n out_breaking="$4"
    local -n out_rest="$5"
    local header

    header="${subject%%: *}"
    out_rest="${subject#*: }"
    [[ -z ${out_rest} || ${out_rest} == "${subject}" ]] && return 1
    [[ ${#out_rest} -lt 3 ]] && return 1

    local breaking_flag="false"
    if [[ ${header} == *'!'* ]]; then
        breaking_flag="true"
        header="${header//'!'/}"
    fi
    # shellcheck disable=SC2034
    out_breaking="${breaking_flag}"

    if [[ ${header} == *"("*")" ]]; then
        out_type="${header%%(*}"
        out_scope="${header#*(}"
        out_scope="${out_scope%%)*}"
    else
        out_type="${header}"
        out_scope=""
    fi

    [[ -z ${out_type} ]] && return 1

    if is_conventional_type "${out_type}"; then
        return 0
    fi

    if [[ ${out_type} =~ ^[a-zA-Z][a-zA-Z0-9_-]*$ ]]; then
        return 0
    fi

    return 1
}

#######################################
# release_commit_shas_json: Build commit_shas JSON array for one release version
#
# Globals:
#   COMMITS_JSON - Collected commits
#
# Arguments:
#   $1 - Version without leading v
#   $2 - Tag anchor commit SHA
#   $3 - Optional comma-separated quoted pin-commit SHA list
#
# Outputs:
#   JSON array string to stdout
#
# Returns:
#   0 on success
#
#######################################
function release_commit_shas_json {
    local version="$1"
    local tag_sha="$2"
    local pin_commit_list="${3:-}"
    local -A seen=()
    local -a sha_list=()
    local commit_json sha entry prev_tag_sha

    # Previous release: highest vX.Y.Z tag (same ^vX.Y.Z$ rule as collect_releases) reachable from the tag parent
    prev_tag_sha=""
    while IFS= read -r entry; do
        [[ ${entry} =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
        prev_tag_sha="$(git rev-parse "${entry}^{commit}" 2> /dev/null || true)"
        break
    done < <(git tag --merged "${tag_sha}^" --sort=-v:refname 2> /dev/null || true)

    if [[ -n ${pin_commit_list} ]]; then
        while IFS= read -r entry; do
            [[ -z ${entry} ]] && continue
            sha="${entry//\"/}"
            [[ -n ${seen["${sha}"]+x} ]] && continue
            seen["${sha}"]=1
            sha_list+=("\"${sha}\"")
        done < <(printf '%s' "${pin_commit_list}" | tr ',' '\n')
    fi

    for commit_json in "${COMMITS_JSON[@]}"; do
        sha="$(jq -r '.sha' <<< "${commit_json}")"
        [[ -n ${seen["${sha}"]+x} ]] && continue
        if commit_in_tag_release_range "${sha}" "${tag_sha}" "${prev_tag_sha}"; then
            seen["${sha}"]=1
            sha_list+=("\"${sha}\"")
        fi
    done

    if [[ ${#sha_list[@]} -eq 0 ]]; then
        printf '[%s]' "\"${tag_sha}\""
        return 0
    fi

    local joined=""
    for sha in "${sha_list[@]}"; do
        if [[ -n ${joined} ]]; then
            joined+=","
        fi
        joined+="${sha}"
    done
    printf '[%s]' "${joined}"
}

#######################################
# release_object_json: Build one release object as JSON
#
# Globals:
#   None
#
# Arguments:
#   $1 - Version without leading v
#   $2 - Tag name (e.g. v1.8.16)
#   $3 - Tag or anchor commit SHA
#   $4 - Release date (YYYY-MM-DD)
#   $5 - JSON array string of commit SHAs
#
# Outputs:
#   JSON object to stdout
#
# Returns:
#   0 on success
#
#######################################
function release_object_json {
    json_object \
        version "$1" \
        tag "$2" \
        tag_sha "$3" \
        date "$4" \
        commit_shas "$5"
}

#######################################
# resolve_compare_url: Set COMPARE_URL from repository context and active range
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
#######################################
function resolve_compare_url {
    COMPARE_URL=""

    if [[ -z ${REPOSITORY_URL} || -z ${HEAD_SHA} ]]; then
        return 0
    fi

    if [[ ${SCOPE} == "range" && -n ${SINCE_REF} ]]; then
        COMPARE_URL="${REPOSITORY_URL}/compare/${SINCE_REF}...${HEAD_SHA}"
    fi
}

#######################################
# resolve_repository_context: Populate REPOSITORY and REPOSITORY_URL
#
# Description:
#   Prefer CHANGELOG_* overrides, then GitHub Actions env, then git remote.
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
#######################################
function resolve_repository_context {
    local detected_repo=""

    if [[ -n ${REPOSITORY_URL} ]]; then
        REPOSITORY_URL="${REPOSITORY_URL%/}"
        if [[ -z ${REPOSITORY} ]]; then
            if [[ ${REPOSITORY_URL} =~ github\.com/([^/]+/[^/]+)$ ]]; then
                REPOSITORY="${BASH_REMATCH[1]}"
            fi
        fi
        return 0
    fi

    if [[ -n ${GITHUB_SERVER_URL:-} && -n ${GITHUB_REPOSITORY:-} ]]; then
        REPOSITORY="${GITHUB_REPOSITORY}"
        REPOSITORY_URL="${GITHUB_SERVER_URL%/}/${GITHUB_REPOSITORY}"
        return 0
    fi

    if [[ -n ${REPOSITORY} ]]; then
        REPOSITORY_URL="https://github.com/${REPOSITORY}"
        return 0
    fi

    if detected_repo="$(get_repository_from_git)"; then
        REPOSITORY="${detected_repo}"
        REPOSITORY_URL="https://github.com/${REPOSITORY}"
        return 0
    fi

    REPOSITORY=""
    REPOSITORY_URL=""
}

#######################################
# oldest_documented_version: Print the lowest `## [x.y.z]` version in the changelog
#
# Globals:
#   CHANGELOG_FILE
#
# Outputs:
#   Version without leading v, or nothing when none is documented
#
# Returns:
#   0
#######################################
function oldest_documented_version {
    [[ -f ${CHANGELOG_FILE} ]] || return 0
    { grep -oE '^## \[[0-9]+\.[0-9]+\.[0-9]+\]' "${CHANGELOG_FILE}" || true; } \
        | tr -d "#[] " | sort -V | sed -n 1p
}

#######################################
# version_older_than_changelog: Return 0 when a version predates the changelog
#
# Arguments:
#   $1 - Version without leading v
#   $2 - Oldest documented version (empty: no floor, returns 1)
#
# Returns:
#   0 when $1 < $2, 1 otherwise
#######################################
function version_older_than_changelog {
    [[ -n $2 && $1 != "$2" ]] || return 1
    [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1)" == "$1" ]]
}

#######################################
# version_documented_in_changelog: Return 0 when ## [version] exists
#
# Globals:
#   None
#
# Arguments:
#   $1 - Semantic version without leading v (e.g. 1.8.16)
#
# Outputs:
#   None
#
# Returns:
#   0 when documented, 1 otherwise
#
#######################################
function version_documented_in_changelog {
    local version="$1"

    [[ -f ${CHANGELOG_FILE} ]] || return 1
    grep -qE "^## \\[${version//./\\.}\\]" "${CHANGELOG_FILE}"
}

#######################################
# main: Entry point
#
# Globals:
#   None
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   None
#
# Returns:
#   0 on success; exits 1 after emitting error JSON on fatal errors
#
# Usage:
#   main "$@"
#
#######################################
function main {
    ensure_dependencies bash git jq
    configure_detect_environment
    parse_arguments "$@"
    collect_commits
    collect_releases
    output_json
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
