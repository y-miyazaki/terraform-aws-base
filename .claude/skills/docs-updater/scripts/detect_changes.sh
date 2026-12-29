#!/bin/bash
#######################################
# Description: Detect code changes and identify candidate documentation files
#
# Usage: ./detect_changes.sh [--scope staged|all|range] [--since <ref>] [--paths <paths or globs>]
#   --scope    Cursor axis (default: staged for hooks/manual)
#              staged: git diff --cached only
#              all: enumerate all candidate documentation paths (DOC_GLOBS or default markdown discovery)
#              range: git diff <ref>..HEAD (requires --since)
#   --since    Git ref for range scope (commit SHA from state cursor (when supplied))
#   --paths    Comma-separated repository-relative paths or globs; keep only candidate docs inside them
#              (matching rules: repo_path_in_scope in lib/repo_paths.sh; empty = no filter)
#
# Output:
# - JSON object with changed_files, deleted_files, renamed_files, affected_docs, commit_range, skip
#
# Design Rules:
# - Collect changed files with diff-filter for accurate rename/delete detection
# - Output facts only; Skill builds semantic findings[]
# - Candidate doc paths: caller env DOCS_UPDATER_DOC_GLOBS (comma-separated globs);
#   optional DOCS_UPDATER_EXTRA_FILES (comma-separated non-markdown doc config paths)
# - When DOCS_UPDATER_DOC_GLOBS is unset, discover all *.md excluding generated/hidden paths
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
#   DOCS_UPDATER_DOCS_ROOT     Documentation tree root (default: docs; hook/manual path)
#   DOCS_UPDATER_SITE_CONFIG   Site navigation config path (default: mkdocs.yml; hook/manual path)
#   DOCS_UPDATER_DOC_GLOBS      Comma-separated glob patterns for candidate doc discovery (automation path)
#   DOCS_UPDATER_EXTRA_FILES    Comma-separated non-markdown documentation config paths (automation path)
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
SCOPE="staged"
SINCE_REF=""
PATH_SCOPE=""
COMMIT_RANGE=""

declare -a CHANGED_FILES=()
declare -a RENAMED_FILES=()
declare -a DELETED_FILES=()
declare -a AFFECTED_DOCS=()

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
#   Exits with code 1
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << 'EOF'
Usage: detect_changes.sh [--scope staged|all|range] [--since <ref>] [--paths <paths or globs>]

Description:
    Detect code changes and identify candidate documentation files.

Options:
    --scope    Cursor axis (default: staged)
               staged: git diff --cached only
               all: enumerate all candidate documentation paths (not working-tree diff)
               range: git diff <ref>..HEAD (requires --since)
    --since    Git ref for range scope (commit SHA from state cursor (when supplied))
    --paths    Comma-separated paths or globs; keep only candidate docs inside them (default: no filter)

Examples:
    ./detect_changes.sh
    ./detect_changes.sh --scope all
    ./detect_changes.sh --scope range --since abc1234
    ./detect_changes.sh --scope all --paths 'docs,README.md'
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Git ref for range scope
#   PATH_SCOPE - Comma-separated paths or globs that limit candidate docs
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   None
#
# Returns:
#   None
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
            --paths)
                if [[ $# -lt 2 ]]; then
                    output_error "--paths requires a value"
                fi
                PATH_SCOPE="$2"
                shift 2
                ;;
            *)
                output_error "Unknown argument: $1"
                ;;
        esac
    done

    if [[ ${SCOPE} != "staged" && ${SCOPE} != "all" && ${SCOPE} != "range" ]]; then
        output_error "--scope must be staged, all, or range"
    fi

    if [[ ${SCOPE} == "range" && -z ${SINCE_REF} ]]; then
        output_error "--scope range requires --since <ref>"
    fi
}

#######################################
# append_docs_for_hook_path: Collect docs for interactive/hook discovery
#
# Root markdown, docs tree, nested README files, and site config.
#
# Globals:
#   AFFECTED_DOCS - Output array of candidate document paths
#   DOCS_UPDATER_DOCS_ROOT - Documentation tree root
#   DOCS_UPDATER_SITE_CONFIG - Site navigation config path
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
#   append_docs_for_hook_path
#
#######################################
function append_docs_for_hook_path {
    local doc_file
    local -a find_args

    while IFS= read -r doc_file; do
        append_unique_doc "${doc_file}"
    done < <(find . -maxdepth 1 -name '*.md' -type f -print 2> /dev/null | sed 's|^\./||' | repo_filter_paths)

    if [[ -d ${DOCS_UPDATER_DOCS_ROOT} ]]; then
        while IFS= read -r doc_file; do
            append_unique_doc "${doc_file}"
        done < <(find "${DOCS_UPDATER_DOCS_ROOT}" -name '*.md' -type f -print 2> /dev/null | repo_filter_paths || true)
    fi

    find_args=(. -mindepth 2)
    repo_append_find_prune_args find_args "${DOCS_UPDATER_DOCS_ROOT}"
    find_args+=(-name 'README.md' -type f -print)
    while IFS= read -r doc_file; do
        append_unique_doc "${doc_file}"
    done < <(find "${find_args[@]}" 2> /dev/null | sed 's|^\./||' | repo_filter_paths || true)

    append_unique_doc "${DOCS_UPDATER_SITE_CONFIG}"
}

#######################################
# append_docs_from_extra_files: Add configured non-markdown documentation files
#
# Append paths from DOCS_UPDATER_EXTRA_FILES when each file exists.
#
# Globals:
#   AFFECTED_DOCS - Output array of candidate document paths
#   DOCS_UPDATER_EXTRA_FILES - Comma-separated repository-relative paths (caller env)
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
#   append_docs_from_extra_files
#
#######################################
function append_docs_from_extra_files {
    local -a extras=()
    local extra

    [[ -z ${DOCS_UPDATER_EXTRA_FILES:-} ]] && return 0

    IFS=',' read -ra extras <<< "${DOCS_UPDATER_EXTRA_FILES}"
    for extra in "${extras[@]}"; do
        append_unique_doc "$(trim_whitespace "${extra}")"
    done
}

#######################################
# append_docs_from_find: Discover markdown files with standard prune paths
#
# Find repository markdown files excluding generated and hidden directories.
#
# Globals:
#   AFFECTED_DOCS - Output array of candidate document paths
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
#   append_docs_from_find
#
#######################################
function append_docs_from_find {
    local -a find_args=(.)
    local doc_file

    repo_append_find_prune_args find_args
    find_args+=(-name '*.md' -type f -print)

    while IFS= read -r doc_file; do
        append_unique_doc "${doc_file}"
    done < <(find "${find_args[@]}" 2> /dev/null | sed 's|^\./||' | repo_filter_paths)
}

#######################################
# append_docs_from_globs: Expand comma-separated globs into AFFECTED_DOCS
#
# Resolve caller-configured glob patterns into existing documentation paths.
#
# Globals:
#   AFFECTED_DOCS - Output array of candidate document paths
#
# Arguments:
#   $1 - Comma-separated glob patterns (repository-relative)
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   append_docs_from_globs "${DOCS_UPDATER_DOC_GLOBS}"
#
#######################################
function append_docs_from_globs {
    local globs_csv="$1"
    local -a globs=()
    local glob pattern match

    IFS=',' read -ra globs <<< "${globs_csv}"
    shopt -s globstar nullglob
    for glob in "${globs[@]}"; do
        pattern="$(trim_whitespace "${glob}")"
        [[ -z ${pattern} ]] && continue
        for match in ${pattern}; do
            match="${match#./}"
            append_unique_doc "${match}"
        done
    done
    shopt -u globstar nullglob
}

#######################################
# append_unique_doc: Add a documentation path once to AFFECTED_DOCS
#
# Append a repository-relative path when the file exists and is not duplicated.
#
# Globals:
#   AFFECTED_DOCS - Output array of candidate document paths
#
# Arguments:
#   $1 - Repository-relative file path
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   append_unique_doc "docs/guide/overview.md"
#
#######################################
function append_unique_doc {
    local path="$1"
    local existing

    [[ -z ${path} ]] && return 0
    [[ ! -f ${path} ]] && return 0
    if repo_path_should_skip "${path}"; then
        return 0
    fi

    for existing in "${AFFECTED_DOCS[@]}"; do
        [[ ${existing} == "${path}" ]] && return 0
    done
    AFFECTED_DOCS+=("${path}")
}

#######################################
# apply_path_scope: Drop candidate docs that are outside PATH_SCOPE
#
# Globals:
#   PATH_SCOPE - Comma-separated paths or globs (empty = keep all)
#   AFFECTED_DOCS - Candidate document paths (filtered in place)
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 always
#
# Usage:
#   apply_path_scope
#
#######################################
function apply_path_scope {
    local doc
    local -a docs=(${AFFECTED_DOCS[@]+"${AFFECTED_DOCS[@]}"})

    [[ -z ${PATH_SCOPE} ]] && return 0
    AFFECTED_DOCS=()
    for doc in ${docs[@]+"${docs[@]}"}; do
        if repo_path_in_scope "${PATH_SCOPE}" "${doc}"; then
            AFFECTED_DOCS+=("${doc}")
        fi
    done
}

#######################################
# collect_affected_docs: Collect candidate documentation files
#
# When non-markdown changes or markdown deletes/renames exist, populate
# AFFECTED_DOCS from automation globs, generic markdown scan, or hook defaults.
#
# Globals:
#   CHANGED_FILES - Source of change detection
#   DELETED_FILES - Deleted files
#   RENAMED_FILES - Renamed files
#   AFFECTED_DOCS - Output array of candidate document paths
#   DOCS_UPDATER_DOC_GLOBS - Comma-separated glob patterns (caller env)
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
#   collect_affected_docs
#
#######################################
function collect_affected_docs {
    local has_relevant_change="false"
    local all_files=("${CHANGED_FILES[@]}" "${DELETED_FILES[@]}")

    local rename
    for rename in "${RENAMED_FILES[@]}"; do
        all_files+=("${rename%%->*}")
        all_files+=("${rename##*->}")
    done

    local file
    for file in "${all_files[@]}"; do
        [[ -z ${file} ]] && continue
        case "${file}" in
            *.md) ;; # markdown-only changes checked below
            *)
                has_relevant_change="true"
                break
                ;;
        esac
    done

    # Markdown renames or deletions can break cross-references
    if [[ ${has_relevant_change} == "false" ]]; then
        if [[ ${#DELETED_FILES[@]} -gt 0 || ${#RENAMED_FILES[@]} -gt 0 ]]; then
            local item
            for item in "${DELETED_FILES[@]}"; do
                [[ ${item} == *.md ]] && has_relevant_change="true" && break
            done
            if [[ ${has_relevant_change} == "false" ]]; then
                for item in "${RENAMED_FILES[@]}"; do
                    [[ ${item} == *.md* ]] && has_relevant_change="true" && break
                done
            fi
        fi
    fi

    if [[ ${has_relevant_change} == "false" ]]; then
        return
    fi

    if [[ -n ${DOCS_UPDATER_DOC_GLOBS:-} ]]; then
        append_docs_from_globs "${DOCS_UPDATER_DOC_GLOBS}"
        append_docs_from_extra_files
    elif [[ -n ${DOCS_UPDATER_EXTRA_FILES:-} ]]; then
        append_docs_from_find
        append_docs_from_extra_files
    elif [[ ${SCOPE} == "staged" ]]; then
        append_docs_for_hook_path
    elif [[ ${DOCS_UPDATER_DOCS_ROOT} != "docs" || ${DOCS_UPDATER_SITE_CONFIG} != "mkdocs.yml" ]]; then
        append_docs_for_hook_path
    else
        append_docs_from_find
        append_unique_doc "${DOCS_UPDATER_SITE_CONFIG}"
    fi
}

#######################################
# collect_all_candidate_docs: Enumerate candidate docs for --scope all
#
# Globals:
#   AFFECTED_DOCS - Output array of candidate document paths
#   DOCS_UPDATER_DOC_GLOBS - Comma-separated glob patterns (caller env)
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
#   collect_all_candidate_docs
#
#######################################
function collect_all_candidate_docs {
    AFFECTED_DOCS=()
    if [[ -n ${DOCS_UPDATER_DOC_GLOBS:-} ]]; then
        append_docs_from_globs "${DOCS_UPDATER_DOC_GLOBS}"
        append_docs_from_extra_files
    else
        append_docs_from_find
        append_docs_from_extra_files
        append_unique_doc "${DOCS_UPDATER_SITE_CONFIG}"
    fi
}

#######################################
# collect_changes: Collect changed files from git
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Range start ref
#   COMMIT_RANGE - Populated for range scope
#   CHANGED_FILES - Array of changed file paths
#   RENAMED_FILES - Array of old->new rename pairs
#   DELETED_FILES - Array of deleted file paths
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
#   collect_changes
#
#######################################
function collect_changes {
    if ! git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        output_error "Not a git repository"
    fi

    local diff_ref

    if [[ ${SCOPE} == "range" ]]; then
        # An unreadable ref would list no files and read as "nothing to do"
        if ! git rev-parse --verify --quiet "${SINCE_REF}^{commit}" > /dev/null; then
            output_error "--since is not a commit in this repository: ${SINCE_REF}"
        fi
        diff_ref="${SINCE_REF}..HEAD"
        COMMIT_RANGE="${diff_ref}"
    else
        local use_head="false"

        if [[ ${SCOPE} == "staged" ]]; then
            local staged_count
            staged_count="$(git diff --cached --name-only 2> /dev/null | wc -l)"
            if [[ ${staged_count} -eq 0 ]]; then
                use_head="true"
            fi
        else
            output_error "--scope must be staged, all, or range"
        fi

        diff_ref="--cached"
        if [[ ${use_head} == "true" ]]; then
            diff_ref="HEAD"
        fi
        COMMIT_RANGE="${diff_ref}"
    fi

    # core.quotePath=false: git's default quoting turns a non-ASCII path into a name that matches no file
    mapfile -t CHANGED_FILES < <(git -c core.quotePath=false diff "${diff_ref}" --name-only --diff-filter=ACMR 2> /dev/null | repo_filter_paths || true)
    mapfile -t DELETED_FILES < <(git -c core.quotePath=false diff "${diff_ref}" --name-only --diff-filter=D 2> /dev/null | repo_filter_paths || true)

    local rename_lines
    mapfile -t rename_lines < <(git -c core.quotePath=false diff "${diff_ref}" -M --diff-filter=R --name-status 2> /dev/null || true)
    local line
    for line in "${rename_lines[@]}"; do
        [[ -z ${line} ]] && continue
        local old new
        old="$(echo "${line}" | cut -f2)"
        new="$(echo "${line}" | cut -f3)"
        if [[ -n ${old} && -n ${new} ]]; then
            repo_apply_git_rename "${old}" "${new}" RENAMED_FILES DELETED_FILES CHANGED_FILES
        fi
    done

}

#######################################
# configure_detect_environment: Normalize domain env into globals once at startup
#
# Globals:
#   DOCS_UPDATER_DOCS_ROOT - Documentation tree root
#   DOCS_UPDATER_SITE_CONFIG - Site navigation config path
#   DOCS_UPDATER_DOC_GLOBS - Comma-separated glob patterns for candidate doc discovery
#   DOCS_UPDATER_EXTRA_FILES - Comma-separated non-markdown documentation config paths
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
    DOCS_UPDATER_DOCS_ROOT="${DOCS_UPDATER_DOCS_ROOT:-docs}"
    DOCS_UPDATER_DOCS_ROOT="${DOCS_UPDATER_DOCS_ROOT#./}"
    DOCS_UPDATER_SITE_CONFIG="${DOCS_UPDATER_SITE_CONFIG:-mkdocs.yml}"
    DOCS_UPDATER_SITE_CONFIG="${DOCS_UPDATER_SITE_CONFIG#./}"
    DOCS_UPDATER_DOC_GLOBS="${DOCS_UPDATER_DOC_GLOBS:-}"
    DOCS_UPDATER_EXTRA_FILES="${DOCS_UPDATER_EXTRA_FILES:-}"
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
# output_error: Print structured JSON error and exit
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Git ref for range scope
#   COMMIT_RANGE - Active diff range label
#
# Arguments:
#   $1 - Error message
#
# Outputs:
#   None
#
# Returns:
#   Exits with code 1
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

    json_object \
        status "error" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        commit_range "${COMMIT_RANGE}" \
        skip "true" \
        changed_files "[]" \
        deleted_files "[]" \
        renamed_files "[]" \
        affected_docs "[]" \
        message "${message}"
    exit 1
}

#######################################
# output_json: Print structured JSON result using lib/json.sh helpers
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Range start ref
#   COMMIT_RANGE - Active diff range label
#   CHANGED_FILES - Array of changed file paths
#   DELETED_FILES - Array of deleted file paths
#   RENAMED_FILES - Array of old->new rename pairs
#   AFFECTED_DOCS - Array of candidate document paths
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
    if [[ ${#AFFECTED_DOCS[@]} -eq 0 ]]; then
        skip="true"
    fi

    json_object \
        status "ok" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        commit_range "${COMMIT_RANGE}" \
        skip "${skip}" \
        changed_files "$(json_string_array "${CHANGED_FILES[@]}")" \
        deleted_files "$(json_string_array "${DELETED_FILES[@]}")" \
        renamed_files "$(json_string_array "${RENAMED_FILES[@]}")" \
        affected_docs "$(json_string_array "${AFFECTED_DOCS[@]}")"
}

#######################################
# trim_whitespace: Remove leading and trailing whitespace from a string
#
# Globals:
#   None
#
# Arguments:
#   $1 - Input string
#
# Outputs:
#   Trimmed string on stdout
#
# Returns:
#   0 on success
#
# Usage:
#   value="$(trim_whitespace "${input}")"
#
#######################################
function trim_whitespace {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "${value}"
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
#   0 always
#
# Usage:
#   main "$@"
#
#######################################
function main {
    ensure_dependencies bash git jq
    configure_detect_environment
    parse_arguments "$@"
    if [[ ${SCOPE} == "all" ]]; then
        COMMIT_RANGE="all"
        CHANGED_FILES=()
        DELETED_FILES=()
        RENAMED_FILES=()
        collect_all_candidate_docs
    else
        collect_changes
        collect_affected_docs
    fi
    apply_path_scope
    output_json
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
