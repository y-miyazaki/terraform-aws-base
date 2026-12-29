#!/bin/bash
#######################################
# Description: Detect language-agnostic facts for the test-gap automation (thin detect)
#
# Usage: ./detect_test_gap.sh [--scope staged|all|range] [--since <ref>] [--paths <paths or globs>]
#   --scope    Cursor axis (default: all)
#              all: full pass
#              range: requires --since; echoes since/commit_range
#              staged: accepted for CLI parity; same output as all
#   --since    Git ref for range scope (commit SHA from state cursor)
#   --paths    Comma-separated repository-relative paths or globs; keep only hotspots and gaps inside them
#              (matching rules: repo_path_in_scope in lib/repo_paths.sh; empty = no filter)
#
# Output:
# - JSON object: status, scope, since, commit_range, skip (always false),
#   hotspots[] (git churn), gaps[] (unpaired sources, low-coverage files), ledger {file, processed[]}, warnings[],
#   verifier_context (markdown listing processed ledger paths for the Checker; empty when none)
#
# Design Rules:
# - Emit facts only; never decide that tests are missing (the maker agent selects targets)
# - skip is always false so the schedule always reaches the maker (spec: thin detect)
# - Language-neutral sensors only: test files are recognized by directory and file-name conventions,
#   and coverage comes from an LCOV report the caller already produced (this script never runs tests)
# - Per-sensor recoverable failures append to warnings[] and continue
# - Fatal errors emit status=error JSON and exit 1
# - Source shared helpers from scripts/lib/all.sh (synced by the repository's skill-lib sync script)
#
# Dependencies:
# - bash (POSIX bash, /bin/bash)
# - git
# - jq
#
# Optional environment:
#   TEST_GAP_LEDGER_FILE     Ledger path, repository-relative (default: .loop/state-test-gap-ledger.json)
#   TEST_GAP_CHURN_WINDOW    Git log --since window for churn hotspots (default: 90.days)
#   TEST_GAP_CHURN_MIN       Minimum commit touches per path (default: 3)
#   TEST_GAP_CHURN_TOP       Maximum churn hotspots to emit (default: 20)
#   TEST_GAP_UNPAIRED_TOP    Maximum unpaired source files in gaps[] (default: 20)
#   TEST_GAP_COVERAGE_FILE   LCOV report path, repository-relative; empty turns the coverage sensor off (default: empty)
#   TEST_GAP_COVERAGE_MAX_PCT Emit files below this line coverage percent (default: 80)
#   TEST_GAP_COVERAGE_TOP    Maximum low-coverage files in gaps[] (default: 20)
#   TEST_GAP_RETENTION_DAYS  Days a ledger entry stays visible (default: 30; a non-numeric value warns and falls back to 30)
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
PATH_SCOPE=""
COMMIT_RANGE=""
LEDGER_FILE=""
LEDGER_PROCESSED_JSON="[]"
CHURN_COUNTS=""
NORMALIZED_STEM=""
NORMALIZED_UINT=""
declare -a HOTSPOTS_JSON=()
declare -a GAPS_JSON=()
declare -a WARNINGS=()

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
#   Usage text to stdout
#
# Returns:
#   Exits with code 0
#
#######################################
function show_usage {
    cat << 'EOF'
Usage: detect_test_gap.sh [--scope staged|all|range] [--since <ref>] [--paths <paths or globs>]

Description:
    Emit language-agnostic facts (git churn hotspots, unpaired sources, low-coverage files from an
    LCOV report, processed ledger entries) for the test-gap skill. Never decides that tests are missing; skip is always false.

Options:
    --scope    Cursor axis (default: all)
               all: full pass
               range: requires --since
               staged: accepted for CLI parity
    --since    Git ref for range scope
    --paths    Comma-separated paths or globs; keep only hotspots and gaps inside them (default: no filter)

Examples:
    ./detect_test_gap.sh
    ./detect_test_gap.sh --scope range --since abc1234
    ./detect_test_gap.sh --paths 'scripts,docs/**/*.md'
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   SCOPE, SINCE_REF, PATH_SCOPE - Set
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   Calls output_error on invalid input; show_usage on -h/--help
#
# Returns:
#   None
#
#######################################
function parse_arguments {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                show_usage
                ;;
            --scope)
                [[ $# -lt 2 ]] && output_error "--scope requires a value"
                SCOPE="$2"
                shift 2
                ;;
            --since)
                [[ $# -lt 2 ]] && output_error "--since requires a value"
                SINCE_REF="$2"
                shift 2
                ;;
            --paths)
                [[ $# -lt 2 ]] && output_error "--paths requires a value"
                PATH_SCOPE="$2"
                shift 2
                ;;
            *)
                output_error "Unknown argument: $1"
                ;;
        esac
    done

    case "${SCOPE}" in
        staged | all | range) ;;
        *) output_error "--scope must be staged, all, or range" ;;
    esac
    if [[ ${SCOPE} == "range" && -z ${SINCE_REF} ]]; then
        output_error "--scope range requires --since <ref>"
    fi
}

#######################################
# collect_churn_hotspots: Emit churn hotspots from the churn counts
#
# Globals:
#   CHURN_COUNTS - Read ("<count> <path>" lines, most edited first)
#   HOTSPOTS_JSON - Output array of hotspot objects (appended)
#   PATH_SCOPE - Read; hotspots outside the paths/globs are dropped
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
#######################################
function collect_churn_hotspots {
    local window="${TEST_GAP_CHURN_WINDOW:-90.days}"
    local min_count="${TEST_GAP_CHURN_MIN:-3}"
    local top_n="${TEST_GAP_CHURN_TOP:-20}"
    local emitted=0
    local count path

    [[ -z ${CHURN_COUNTS} ]] && return 0
    while read -r count path; do
        [[ -z ${path} ]] && continue
        if repo_path_should_skip "${path}"; then
            continue
        fi
        if ! repo_path_in_scope "${PATH_SCOPE}" "${path}"; then
            continue
        fi
        if [[ ${count} -lt ${min_count} ]]; then
            break
        fi
        HOTSPOTS_JSON+=("$(json_object \
            path "${path}" \
            kind "churn" \
            count "$(json_number "${count}")" \
            window "${window}")")
        emitted=$((emitted + 1))
        if [[ ${emitted} -ge ${top_n} ]]; then
            break
        fi
    done <<< "${CHURN_COUNTS}"
}

#######################################
# collect_coverage_gaps: Emit low-coverage files from an existing LCOV report
#
# Description:
#   Reads the report named by TEST_GAP_COVERAGE_FILE (LCOV: SF/LF/LH records, which most
#   coverage tools can export). The report is produced by the caller; this script never runs tests.
#
# Globals:
#   TEST_GAP_COVERAGE_FILE - Optional LCOV report path (empty: sensor off)
#   TEST_GAP_COVERAGE_MAX_PCT - Emit files below this line coverage percent (default 80)
#   TEST_GAP_COVERAGE_TOP - Maximum files to emit (default 20)
#   GAPS_JSON - Output array of gap objects (appended)
#   WARNINGS - Warning messages (appended)
#   PATH_SCOPE - Read; files outside the paths/globs are dropped
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 always (failures become warnings)
#
#######################################
function collect_coverage_gaps {
    local report="${TEST_GAP_COVERAGE_FILE:-}"
    local max_pct top_n
    local emitted=0
    local pct found hit path root records

    [[ -z ${report} ]] && return 0
    if [[ ! -f ${report} ]]; then
        WARNINGS+=("coverage file not found: ${report}; coverage sensor skipped")
        return 0
    fi
    normalize_uint TEST_GAP_COVERAGE_MAX_PCT 80
    max_pct="${NORMALIZED_UINT}"
    normalize_uint TEST_GAP_COVERAGE_TOP 20
    top_n="${NORMALIZED_UINT}"
    root="$(git rev-parse --show-toplevel)/"
    # A file may appear in several records (one per test section, or under an absolute and a relative
    # spelling): strip the root and "./" first, then sum per file before computing the percent.
    records="$(awk -v root="${root}" '
        { sub(/\r$/, "") }
        /^SF:/ {
            sf = substr($0, 4)
            if (index(sf, root) == 1) sf = substr(sf, length(root) + 1)
            if (substr(sf, 1, 2) == "./") sf = substr(sf, 3)
            lf = 0; lh = 0
        }
        /^LF:/ { lf = substr($0, 4) }
        /^LH:/ { lh = substr($0, 4) }
        /^end_of_record/ { if (sf != "") { tf[sf] += lf; th[sf] += lh }; sf = "" }
        END { for (f in tf) if (tf[f] > 0) printf "%d %d %d %s\n", int(100 * th[f] / tf[f]), tf[f], th[f], f }
    ' "${report}" | sort -k1,1n -k2,2nr)"
    if [[ -z ${records} ]]; then
        WARNINGS+=("coverage file has no LCOV records: ${report}; coverage sensor skipped")
        return 0
    fi

    while read -r pct found hit path; do
        [[ ${emitted} -ge ${top_n} ]] && break
        [[ ${pct} -lt ${max_pct} ]] || break
        # A path still absolute or missing from the checkout comes from another machine or a stale report.
        [[ ${path} != /* && -f ${path} ]] || continue
        is_test_path "${path}" && continue
        repo_path_should_skip "${path}" && continue
        repo_path_in_scope "${PATH_SCOPE}" "${path}" || continue
        GAPS_JSON+=("$(json_object \
            path "${path}" \
            kind "coverage" \
            pct "$(json_number "${pct}")" \
            lines_found "$(json_number "${found}")" \
            lines_hit "$(json_number "${hit}")")")
        emitted=$((emitted + 1))
    done <<< "${records}"
}

#######################################
# collect_unpaired_sources: Emit edited source files that no test file names or mentions
#
# Description:
#   A language-neutral pairing fact: a source file is unpaired when no test file has the same
#   normalized name (foo.ext, foo_test.ext, foo.test.ext, test_foo.ext, FooTest.ext, foo_spec.ext)
#   and no test file contains its file name. Only files edited in the churn window are examined,
#   most edited first. The result is a hint: a test that covers the file without naming it is missed.
#
# Globals:
#   CHURN_COUNTS - Read
#   TEST_GAP_UNPAIRED_TOP - Maximum files to emit (default 20)
#   GAPS_JSON - Output array of gap objects (appended)
#   PATH_SCOPE - Read; files outside the paths/globs are dropped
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
#######################################
function collect_unpaired_sources {
    local window="${TEST_GAP_CHURN_WINDOW:-90.days}"
    local top_n
    local emitted=0
    local count path file base
    local -a test_files=()
    local -A test_stems=()

    [[ -z ${CHURN_COUNTS} ]] && return 0
    normalize_uint TEST_GAP_UNPAIRED_TOP 20
    top_n="${NORMALIZED_UINT}"
    while IFS= read -r file; do
        is_test_path "${file}" || continue
        test_files+=("${file}")
        normalize_stem "${file}" true
        [[ -n ${NORMALIZED_STEM} ]] && test_stems["${NORMALIZED_STEM}"]=1
    done < <(git -c core.quotePath=false ls-files)

    while read -r count path; do
        [[ ${emitted} -ge ${top_n} ]] && break
        [[ -z ${path} || ! -f ${path} ]] && continue
        is_test_path "${path}" && continue
        base="${path##*/}"
        [[ ${base} == *.* ]] || continue
        [[ ${base,,} =~ \.(md|markdown|txt|rst|json|ya?ml|toml|lock|ini|cfg|conf|csv|svg|png|jpe?g|gif|ico|pdf|sum|mod)$ ]] && continue
        repo_path_should_skip "${path}" && continue
        repo_path_in_scope "${PATH_SCOPE}" "${path}" || continue
        normalize_stem "${path}" false
        [[ -z ${NORMALIZED_STEM} ]] && continue
        [[ -n ${test_stems["${NORMALIZED_STEM}"]:-} ]] && continue
        test_files_mention "${base}" "${test_files[@]}" && continue
        GAPS_JSON+=("$(json_object \
            path "${path}" \
            kind "unpaired" \
            count "$(json_number "${count}")" \
            window "${window}")")
        emitted=$((emitted + 1))
    done <<< "${CHURN_COUNTS}"
}

#######################################
# is_test_path: Tell whether a path is a test file by directory or file name convention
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
#   0 when the path is under a test directory or named like a test file; 1 otherwise
#
#######################################
function is_test_path {
    local path="$1"
    local lower="${1,,}"
    local base="${path##*/}"

    [[ ${lower} =~ (^|/)(tests?|specs?|__tests__|e2e)(/|$) ]] && return 0
    [[ ${base} =~ (_test|\.test|_spec|\.spec|Tests?|Specs?)\.[^.]+$ ]] && return 0
    [[ ${base} =~ ^test_ ]]
}

#######################################
# load_churn_counts: Count edits per path from git log over the churn window
#
# Globals:
#   SCOPE, SINCE_REF - Read; range scope limits the log to the since..HEAD range
#   TEST_GAP_CHURN_WINDOW - Read (default 90.days)
#   CHURN_COUNTS - Set to "<count> <path>" lines, most edited first (empty when none)
#   WARNINGS - Warning messages (appended)
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 always (failures become warnings)
#
#######################################
function load_churn_counts {
    local window="${TEST_GAP_CHURN_WINDOW:-90.days}"
    local log_output
    local -a log_args=(--since="${window}" --name-only --pretty=format:)

    CHURN_COUNTS=""
    if [[ ${SCOPE} == "range" ]]; then
        if ! git rev-parse --verify --quiet "${SINCE_REF}^{commit}" > /dev/null 2>&1; then
            WARNINGS+=("since ref is not a valid commit: ${SINCE_REF}; churn sensor skipped")
            return 0
        fi
        log_args+=("${SINCE_REF}..HEAD")
    fi

    if ! log_output="$(git -c core.quotePath=false log "${log_args[@]}" 2> /dev/null)"; then
        WARNINGS+=("churn sensor skipped: git log failed")
        return 0
    fi
    [[ -z ${log_output} ]] && return 0

    CHURN_COUNTS="$(
        printf '%s\n' "${log_output}" \
            | grep -v '^[[:space:]]*$' \
            | sort \
            | uniq -c \
            | sort -rn
    )"
}

#######################################
# load_ledger_summary: Read recent ledger entries into LEDGER_PROCESSED_JSON
#
# Globals:
#   LEDGER_FILE - Ledger path (repository-relative)
#   TEST_GAP_RETENTION_DAYS - Read (validated; invalid values fall back to 30 with a warning)
#   LEDGER_PROCESSED_JSON - Set to a JSON array of {path, attempts, outcome, processed_at}
#   WARNINGS - Warning messages (appended)
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 always (a missing file is empty; a corrupt file becomes a warning)
#
#######################################
function load_ledger_summary {
    local retention="${TEST_GAP_RETENTION_DAYS:-30}"
    local cutoff

    LEDGER_PROCESSED_JSON="[]"
    if [[ ! ${retention} =~ ^[0-9]+$ ]]; then
        WARNINGS+=("TEST_GAP_RETENTION_DAYS must be a non-negative integer (got: ${retention}); using 30")
        retention=30
    fi
    [[ -f ${LEDGER_FILE} ]] || return 0

    if ! jq -e '.entries | type == "object"' "${LEDGER_FILE}" > /dev/null 2>&1; then
        WARNINGS+=("ledger file is not valid JSON or has no entries object: ${LEDGER_FILE}")
        return 0
    fi

    cutoff="$(date -u -d "${retention} days ago" +%Y-%m-%dT%H:%M:%SZ)"
    LEDGER_PROCESSED_JSON="$(jq -c --arg cutoff "${cutoff}" '
        [.entries | to_entries[]
         | select((.value.processed_at // "") >= $cutoff)
         | {path: .key, attempts: (.value.attempts // 0), outcome: (.value.outcome // ""), processed_at: (.value.processed_at // "")}]
        | sort_by(.path)' "${LEDGER_FILE}")"
}

#######################################
# normalize_stem: Reduce a file name to a comparable stem
#
# Description:
#   Drops the extension and lowercases, mapping "-" to "_". For a test file it also drops the test
#   markers: Test/Tests suffix (FooTest), test_ prefix, _test/.test/_tests/_spec/.spec suffix.
#
# Globals:
#   NORMALIZED_STEM - Set to the stem (a global, not stdout: callers run in a loop without a subshell)
#
# Arguments:
#   $1 - Repository-relative file path
#   $2 - "true" for a test file, "false" for a source file
#
# Outputs:
#   None
#
# Returns:
#   0
#
#######################################
function normalize_stem {
    local stem="${1##*/}"

    stem="${stem%.*}"
    if [[ $2 == "true" ]]; then
        stem="${stem%Tests}"
        stem="${stem%Test}"
    fi
    stem="${stem,,}"
    stem="${stem//-/_}"
    if [[ $2 == "true" ]]; then
        stem="${stem#test_}"
        stem="${stem%_test}"
        stem="${stem%_tests}"
        stem="${stem%.test}"
        stem="${stem%_spec}"
        stem="${stem%.spec}"
    fi
    NORMALIZED_STEM="${stem}"
}

#######################################
# normalize_uint: Read a non-negative integer from an environment variable, or fall back with a warning
#
# Globals:
#   NORMALIZED_UINT - Set to the value, or to the default when the variable is unset or not an integer
#   WARNINGS - Warning messages (appended)
#
# Arguments:
#   $1 - Environment variable name
#   $2 - Default value
#
# Outputs:
#   None
#
# Returns:
#   0
#
#######################################
function normalize_uint {
    local name="$1"
    local default="$2"
    local value="${!name:-${default}}"

    if [[ ! ${value} =~ ^(0|[1-9][0-9]*)$ ]]; then
        WARNINGS+=("${name} must be a non-negative integer without leading zeros (got: ${value}); using ${default}")
        value="${default}"
    fi
    NORMALIZED_UINT="${value}"
}

#######################################
# output_error: Print structured JSON error and exit 1
#
# Globals:
#   SCOPE, SINCE_REF - Read
#
# Arguments:
#   $1 - Error message
#
# Outputs:
#   Error JSON on stdout
#
# Returns:
#   Exits with code 1
#
#######################################
function output_error {
    json_object \
        status "error" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        skip "true" \
        error "$1"
    exit 1
}

#######################################
# output_json: Print the detect result (includes verifier_context markdown built from the ledger)
#
# Globals:
#   SCOPE, SINCE_REF, COMMIT_RANGE, LEDGER_FILE, LEDGER_PROCESSED_JSON, HOTSPOTS_JSON, GAPS_JSON, WARNINGS - Read
#
# Arguments:
#   None
#
# Outputs:
#   Detect JSON on stdout
#
# Returns:
#   0
#
#######################################
function output_json {
    local verifier_context
    verifier_context="$(jq -r --arg file "${LEDGER_FILE}" '
        if length == 0 then ""
        else
            "## test-gap ledger (recently processed test paths)\n"
            + "Source: " + $file + "\n"
            + (map("- " + .path + " (attempts: " + (.attempts | tostring) + ", outcome: " + .outcome + ")") | join("\n"))
            + "\nA target whose test path is listed above must not be selected again unless the PR body states a new reason."
        end' <<< "${LEDGER_PROCESSED_JSON}")"

    json_object \
        status "ok" \
        scope "${SCOPE}" \
        since "${SINCE_REF}" \
        commit_range "${COMMIT_RANGE}" \
        skip "false" \
        hotspots "$(json_array "${HOTSPOTS_JSON[@]}")" \
        gaps "$(json_array "${GAPS_JSON[@]}")" \
        ledger "$(json_object file "${LEDGER_FILE}" processed "${LEDGER_PROCESSED_JSON}")" \
        warnings "$(json_string_array "${WARNINGS[@]}")" \
        verifier_context "${verifier_context}"
}

#######################################
# test_files_mention: Tell whether any test file contains a source file name as a whole word
#
# Globals:
#   None
#
# Arguments:
#   $1 - Source file name (basename with extension)
#   $@ - Test file paths (after $1)
#
# Outputs:
#   None
#
# Returns:
#   0 when a test file contains the name; 1 otherwise (also when there are no test files)
#
#######################################
function test_files_mention {
    local name="$1"
    shift

    [[ $# -gt 0 ]] || return 1
    [[ -n $(printf '%s\0' "$@" | xargs -0 grep -lwF -m1 -- "${name}" 2> /dev/null | head -n 1) ]]
}

#######################################
# main: Entry point
#
# Globals:
#   SCOPE, SINCE_REF, COMMIT_RANGE, LEDGER_FILE - Set and read
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   Detect JSON on stdout
#
# Returns:
#   0 on success; 1 on fatal error (error JSON on stdout)
#
#######################################
function main {
    parse_arguments "$@"

    if ! command -v jq > /dev/null 2>&1; then
        json_emit_minimal_error "jq is required"
        exit 1
    fi
    if ! git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        output_error "Not a git repository"
    fi
    # Churn paths, git ls-files paths and report paths are compared with each other: run from the root.
    cd "$(git rev-parse --show-toplevel)"

    LEDGER_FILE="${TEST_GAP_LEDGER_FILE:-.loop/state-test-gap-ledger.json}"
    [[ ${SCOPE} == "range" ]] && COMMIT_RANGE="${SINCE_REF}..HEAD"

    load_churn_counts
    collect_churn_hotspots
    collect_coverage_gaps
    collect_unpaired_sources
    load_ledger_summary
    output_json
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
