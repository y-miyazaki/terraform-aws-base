#!/bin/bash
#######################################
# Description: Detect mechanical structure hints for refactor automation (H1 only)
#
# Usage: ./detect_refactor.sh [--scope staged|all|range] [--since <ref>] [--paths <paths or globs>]
#   --scope    Cursor axis (default: all)
#              all: enumerate eligible files, then REFACTOR_SCAN_GLOBS filter when set
#              range: files changed in <since>..HEAD matching filter (--since required)
#              staged: git diff --cached only intersect filter
#   --since    Git ref for range scope (commit SHA from state cursor (when supplied))
#   --paths    Comma-separated repository-relative paths or globs; keep only scan files inside them
#              (matching rules: repo_path_in_scope in lib/repo_paths.sh; empty = no filter; applies on top of REFACTOR_SCAN_GLOBS)
#
# Output:
# - JSON object with hints[], commit_range, skip
#
# Design Rules:
# - Emit facts only: duplication_block | oversized_unit (closed kinds)
# - duplication_block compares consecutive non-comment, non-blank lines only; one hint per file pair
# - Binary files are not scanned; REFACTOR_MAX_HINTS caps each kind separately
# - No lint/SAST smell scores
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
#   REFACTOR_DUP_MIN_LINES          Minimum non-comment, non-empty lines for duplication_block (default: 8)
#   REFACTOR_MAX_HINTS              Cap hints emitted per kind per run (default: 20)
#   REFACTOR_OVERSIZED_FILE_LINES   File line threshold for oversized_unit (default: 400)
#   REFACTOR_SCAN_GLOBS             Comma-separated globs to scan (default: empty = all tracked files)
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=lib/all.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib/all.sh"

SCOPE="all"
SINCE_REF=""
COMMIT_RANGE=""
PATH_SCOPE=""

REFACTOR_DUP_MIN_LINES="${REFACTOR_DUP_MIN_LINES:-8}"
REFACTOR_MAX_HINTS="${REFACTOR_MAX_HINTS:-20}"
REFACTOR_OVERSIZED_FILE_LINES="${REFACTOR_OVERSIZED_FILE_LINES:-400}"
REFACTOR_SCAN_GLOBS="${REFACTOR_SCAN_GLOBS:-}"

declare -a SCAN_FILES=()
declare -A HINT_COUNT_BY_KIND=()
declare -a HINTS_JSON=()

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
#   Exits with code 1 after emitting error JSON
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << 'EOF'
Usage: detect_refactor.sh [--scope staged|all|range] [--since <ref>] [--paths <paths or globs>]

Description:
    Detect mechanical structure hints (duplication_block, oversized_unit) for refactor automation.

Options:
    --scope    Cursor axis (default: all)
               all: enumerate eligible files, then REFACTOR_SCAN_GLOBS filter when set
               range: files changed in <since>..HEAD matching filter (--since required)
               staged: git diff --cached only intersect filter
    --since    Git ref for range scope (commit SHA from state cursor (when supplied))
    --paths    Comma-separated paths or globs; keep only scan files inside them (default: no filter)

Examples:
    ./detect_refactor.sh --scope all
    ./detect_refactor.sh --scope range --since abc1234
    ./detect_refactor.sh --paths 'scripts,src/**/*.go'
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   SCOPE - Detection scope
#   SINCE_REF - Git ref for range scope
#   PATH_SCOPE - Comma-separated paths or globs that limit scan files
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
                    emit_error_json "missing value for --scope"
                fi
                SCOPE="$2"
                shift 2
                ;;
            --since)
                if [[ $# -lt 2 ]]; then
                    emit_error_json "missing value for --since"
                fi
                SINCE_REF="$2"
                shift 2
                ;;
            --paths)
                if [[ $# -lt 2 ]]; then
                    emit_error_json "missing value for --paths"
                fi
                PATH_SCOPE="$2"
                shift 2
                ;;
            *)
                emit_error_json "unknown argument: $1"
                ;;
        esac
    done
}

#######################################
# append_hint_json: Append one hint object string to HINTS_JSON
#
# Globals:
#   HINTS_JSON, HINT_COUNT_BY_KIND, REFACTOR_MAX_HINTS (cap per kind, so one kind never crowds out another)
#
# Arguments:
#   $1 - kind
#   $2 - path
#   $3 - detail
#   $4 - lines (number)
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   append_hint_json "oversized_unit" "scripts/foo.sh" "file lines=450" 450
#
#######################################
function append_hint_json {
    local kind="$1"
    local path="$2"
    local detail="$3"
    local lines="$4"

    if [[ ${HINT_COUNT_BY_KIND[${kind}]:-0} -ge ${REFACTOR_MAX_HINTS} ]]; then
        return 0
    fi

    HINT_COUNT_BY_KIND[${kind}]=$((${HINT_COUNT_BY_KIND[${kind}]:-0} + 1))
    HINTS_JSON+=("$(json_object kind "${kind}" path "${path}" detail "${detail}" lines "$(json_number "${lines}")")")
}

#######################################
# append_scan_file: Add a unique, non-empty text file as a scan candidate (binary files are skipped)
#
# Globals:
#   SCAN_FILES - Output file list
#   PATH_SCOPE - Read; files outside the paths/globs are skipped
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
#   append_scan_file "${path}"
#
#######################################
function append_scan_file {
    local path="$1"
    local existing

    [[ -z ${path} ]] && return 0
    is_pruned_path "${path}" && return 0
    path_matches_scan_globs "${path}" || return 0
    repo_path_in_scope "${PATH_SCOPE}" "${path}" || return 0
    [[ -f ${path} ]] || return 0
    # grep -I treats a binary file (NUL byte) as no match; an empty file has nothing to scan either.
    # LC_ALL=C keeps a legacy-encoded text file (invalid UTF-8) in the scan: only NUL bytes mean binary.
    LC_ALL=C grep -qI -- . "${path}" || return 0

    for existing in "${SCAN_FILES[@]}"; do
        [[ ${existing} == "${path}" ]] && return 0
    done
    SCAN_FILES+=("${path}")
}

#######################################
# collect_scan_files: Populate SCAN_FILES for the active scope
#
# Globals:
#   SCAN_FILES - Output file list
#   SCOPE, SINCE_REF, COMMIT_RANGE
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
#   collect_scan_files
#
#######################################
function collect_scan_files {
    local -a candidates=()
    local path

    SCAN_FILES=()

    case "${SCOPE}" in
        staged)
            # core.quotePath=false: git's default quoting turns a non-ASCII path into a name that matches no file
            mapfile -t candidates < <(git -c core.quotePath=false diff --cached --name-only --diff-filter=ACMR 2> /dev/null || true)
            COMMIT_RANGE="staged"
            for path in "${candidates[@]}"; do
                append_scan_file "${path}"
            done
            ;;
        range)
            if [[ -z ${SINCE_REF} ]]; then
                emit_error_json "range scope requires --since"
            fi
            # An unreadable ref would list no files and read as "nothing to do"
            if ! git rev-parse --verify --quiet "${SINCE_REF}^{commit}" > /dev/null; then
                emit_error_json "--since is not a commit in this repository: ${SINCE_REF}"
            fi
            mapfile -t candidates < <(git -c core.quotePath=false diff --name-only --diff-filter=ACMR "${SINCE_REF}"..HEAD 2> /dev/null || true)
            COMMIT_RANGE="${SINCE_REF}..$(git rev-parse HEAD 2> /dev/null || echo HEAD)"
            for path in "${candidates[@]}"; do
                append_scan_file "${path}"
            done
            ;;
        all)
            COMMIT_RANGE="HEAD"
            collect_scan_files_from_globs
            ;;
        *)
            emit_error_json "invalid scope: ${SCOPE}"
            ;;
    esac
}

#######################################
# collect_scan_files_from_globs: Populate SCAN_FILES via globstar expansion
#
# Globals:
#   SCAN_FILES, REFACTOR_SCAN_GLOBS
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
#   collect_scan_files_from_globs
#
#######################################
function collect_scan_files_from_globs {
    local glob_part match
    local -a globs=()

    if ! has_scan_globs; then
        mapfile -t globs < <(git -c core.quotePath=false ls-files 2> /dev/null || true)
        for match in "${globs[@]}"; do
            append_scan_file "${match}"
        done
        return 0
    fi
    IFS=',' read -ra globs <<< "${REFACTOR_SCAN_GLOBS}"
    shopt -s globstar nullglob
    for glob_part in "${globs[@]}"; do
        glob_part="$(trim_whitespace "${glob_part}")"
        [[ -z ${glob_part} ]] && continue
        for match in ${glob_part}; do
            match="${match#./}"
            append_scan_file "${match}"
        done
    done
    shopt -u globstar nullglob
}

#######################################
# configure_detect_environment: Load domain env into globals and enter the repository root
#
# Globals:
#   REFACTOR_* - Detect thresholds and scan globs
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
    local repo_root
    repo_root="$(git rev-parse --show-toplevel 2> /dev/null || true)"
    if [[ -n ${repo_root} ]]; then
        cd "${repo_root}" || return 1
    fi
}

#######################################
# emit_error_json: Print error envelope JSON and exit 1
#
# Globals:
#   SCOPE, SINCE_REF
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
#   emit_error_json "reason"
#
#######################################
function emit_error_json {
    local message="$1"

    if ! command -v jq &> /dev/null; then
        json_emit_minimal_error "${message}"
        exit 1
    fi

    json_object \
        status "error" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        commit_range "" \
        skip "true" \
        message "${message}" \
        hints "[]"
    exit 1
}

#######################################
# emit_ok_json: Print success envelope JSON
#
# Globals:
#   HINTS_JSON, SCOPE, SINCE_REF, COMMIT_RANGE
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
#   emit_ok_json
#
#######################################
function emit_ok_json {
    local skip="true"

    if [[ ${#HINTS_JSON[@]} -gt 0 ]]; then
        skip="false"
    fi

    json_object \
        status "ok" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        commit_range "${COMMIT_RANGE}" \
        skip "${skip}" \
        hints "$(json_array "${HINTS_JSON[@]}")"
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
#   None (calls emit_error_json on missing dependencies)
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
        emit_error_json "Missing required tools: ${missing_tools[*]}. Please install them and ensure they are in PATH."
    fi
}

#######################################
# find_duplication_blocks: Emit one duplication_block hint per file pair across scan set
#
# Globals:
#   SCAN_FILES, REFACTOR_DUP_MIN_LINES, HINTS_JSON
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
#   find_duplication_blocks
#
#######################################
function find_duplication_blocks {
    local min_lines="${REFACTOR_DUP_MIN_LINES}"
    local tmp_dir
    local index_file

    if [[ ${#SCAN_FILES[@]} -eq 0 ]]; then
        return 0
    fi

    tmp_dir="$(mktemp -d)"
    index_file="${tmp_dir}/blocks.tsv"

    awk -v min_lines="${min_lines}" '
        function trim(s) {
            sub(/^[[:space:]]+/, "", s)
            sub(/[[:space:]]+$/, "", s)
            return s
        }
        function is_comment_line(line) {
            return line ~ /^#/ \
                || line ~ /^\/\// \
                || line ~ /^\/\*/ \
                || line ~ /^\*/ \
                || line ~ /^--/
        }
        function make_loc(file, start_line, end_line) {
            return file ":" start_line ":" end_line
        }
        FNR == 1 {
            file = FILENAME
            delete buf
            delete phys_line
            buf_count = 0
        }
        {
            line = trim($0)
            if (line == "" || is_comment_line(line)) {
                next
            }
            buf_count++
            buf[buf_count] = line
            phys_line[buf_count] = FNR
            if (buf_count < min_lines) {
                next
            }
            start_idx = buf_count - min_lines + 1
            start_phys = phys_line[start_idx]
            end_phys = phys_line[buf_count]
            block = ""
            for (i = start_idx; i <= buf_count; i++) {
                block = block buf[i] "\n"
            }
            key = block
            loc = make_loc(file, start_phys, end_phys)
            if (!(key in seen)) {
                seen[key] = loc
            } else {
                print seen[key] "\t" loc "\t" min_lines
            }
        }
    ' "${SCAN_FILES[@]}" > "${index_file}" || true

    if [[ -s ${index_file} ]]; then
        local first_loc second_loc rest pair
        local first_path first_start first_end second_path second_start second_end
        local -A pair_first_start=() pair_first_end=() pair_second_start=() pair_second_end=() pair_extra=()
        local -a pair_order=()
        while IFS=$'\t' read -r first_loc second_loc _; do
            [[ -z ${first_loc} ]] && continue
            first_path="${first_loc%%:*}"
            rest="${first_loc#*:}"
            first_start="${rest%%:*}"
            first_end="${rest#*:}"
            second_path="${second_loc%%:*}"
            rest="${second_loc#*:}"
            second_start="${rest%%:*}"
            second_end="${rest#*:}"
            pair="${first_path}"$'\t'"${second_path}"
            if [[ -z ${pair_first_start[${pair}]:-} ]]; then
                pair_order+=("${pair}")
                pair_first_start[${pair}]="${first_start}"
                pair_first_end[${pair}]="${first_end}"
                pair_second_start[${pair}]="${second_start}"
                pair_second_end[${pair}]="${second_end}"
                pair_extra[${pair}]=0
            elif ((first_start <= pair_first_end[${pair}] + 1 && first_end >= pair_first_start[${pair}] - 1)); then
                # One hint per file pair: sliding windows of one shared region widen its span
                ((first_start < pair_first_start[${pair}])) && pair_first_start[${pair}]="${first_start}"
                ((first_end > pair_first_end[${pair}])) && pair_first_end[${pair}]="${first_end}"
                ((second_start < pair_second_start[${pair}])) && pair_second_start[${pair}]="${second_start}"
                ((second_end > pair_second_end[${pair}])) && pair_second_end[${pair}]="${second_end}"
            else
                # A separate region of the same pair is counted, not merged into one misleading span
                pair_extra[${pair}]=$((pair_extra[${pair}] + 1))
            fi
        done < "${index_file}"
        local suffix
        for pair in "${pair_order[@]}"; do
            first_path="${pair%%$'\t'*}"
            second_path="${pair#*$'\t'}"
            suffix=""
            ((pair_extra[${pair}] > 0)) && suffix=" (more shared windows in ${pair_extra[${pair}]} other places)"
            append_hint_json "duplication_block" "${first_path}" \
                "lines ${pair_first_start[${pair}]}-${pair_first_end[${pair}]} duplicate ${second_path}:${pair_second_start[${pair}]}-${pair_second_end[${pair}]}${suffix}" \
                "$((pair_first_end[${pair}] - pair_first_start[${pair}] + 1))"
        done
    fi

    rm -rf "${tmp_dir}"
}

#######################################
# find_oversized_units: Emit oversized_unit hints for large files
#
# Globals:
#   SCAN_FILES, REFACTOR_OVERSIZED_FILE_LINES, HINTS_JSON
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
#   find_oversized_units
#
#######################################
function find_oversized_units {
    local path
    local line_count

    for path in "${SCAN_FILES[@]}"; do
        line_count="$(wc -l < "${path}" | tr -d ' ')"
        if [[ ${line_count} -gt ${REFACTOR_OVERSIZED_FILE_LINES} ]]; then
            append_hint_json "oversized_unit" "${path}" "file lines=${line_count}" "${line_count}"
        fi
    done
}

#######################################
# has_scan_globs: Test whether a scan glob filter is configured
#
# Globals:
#   REFACTOR_SCAN_GLOBS - Comma-separated glob list
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 when at least one non-blank glob is configured, 1 otherwise
#
# Usage:
#   has_scan_globs || return 0
#
#######################################
function has_scan_globs {
    [[ -n "$(trim_whitespace "${REFACTOR_SCAN_GLOBS//,/ }")" ]]
}

#######################################
# is_pruned_path: Return whether a path must be excluded from scan
#
# Globals:
#   None
#
# Arguments:
#   $1 - Repository-relative file path
#
# Outputs:
#   None
#
# Returns:
#   0 when pruned, 1 when allowed
#
# Usage:
#   if is_pruned_path "${path}"; then continue; fi
#
#######################################
function is_pruned_path {
    local path="$1"
    case "${path}" in
        .git/* | */.git/* | node_modules/* | */node_modules/* | apm_modules/* | */apm_modules/*)
            return 0
            ;;
        docs/report/* | */docs/report/*)
            return 0
            ;;
        .agents/* | .claude/* | .codex/* | .cursor/* | .kiro/* | .vscode/*)
            return 0
            ;;
        # Same intent as the loop platform denylist (DEFAULT_EXECUTE_DENYLIST in
        # .github/actions/lib/loop/edit_paths.sh); this skill script is distributed
        # on its own and cannot source that library, so keep the two lists aligned by hand.
        .env* | */.env* | credentials* | */credentials* | secrets* | */secrets* | *.key | *.p12 | *.pem | *.pfx | id_dsa* | */id_dsa* | id_ecdsa* | */id_ecdsa* | id_ed25519* | */id_ed25519* | id_rsa* | */id_rsa*)
            return 0
            ;;
        *.lock | *.lock.* | *-lock.json | *.sum)
            return 0
            ;;
    esac
    return 1
}

#######################################
# path_matches_scan_globs: Test path against the REFACTOR_SCAN_GLOBS paths and globs (repo_path_in_scope)
#
# Globals:
#   REFACTOR_SCAN_GLOBS - Comma-separated glob list
#
# Arguments:
#   $1 - Repository-relative file path
#
# Outputs:
#   None
#
# Returns:
#   0 when matched or when no glob is configured, 1 otherwise
#
# Usage:
#   path_matches_scan_globs "${path}" && collect
#
#######################################
function path_matches_scan_globs {
    has_scan_globs || return 0
    repo_path_in_scope "${REFACTOR_SCAN_GLOBS}" "$1"
}

#######################################
# trim_whitespace: Remove leading and trailing whitespace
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
    collect_scan_files
    find_duplication_blocks
    find_oversized_units
    emit_ok_json
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
