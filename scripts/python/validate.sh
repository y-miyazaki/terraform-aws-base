#!/bin/bash
#######################################
# Description: Python lint, format, and test validation with ruff and pytest
#
# Usage: ./validate.sh [options] [path ...]
#   options:
#     -h, --help         Display this help message
#     -v, --verbose      Enable verbose output (INFO logs)
#     -q, --quiet        Suppress section banners and INFO logs (errors and the final result stay; cannot be combined with -v)
#     -f, --fix          Apply ruff check --fix and ruff format in place
#         --changed-only Check only .py/.pyi files with uncommitted git changes
#         --skip-tests   Skip pytest
#   arguments:
#     path               Directory, .py, or .pyi file to check, repeatable (optional; with --changed-only it narrows the changed set)
#
# Design Rules:
#   - Read-only by default: files change only with --fix.
#   - Steps run in a fixed order (ruff check, ruff format, pytest) and a failing step does not stop the later ones.
#   - ruff and pytest read the project's own configuration; this script adds no rule selection.
#   - pytest gets only the path arguments that are directories or test files (test_*.py, *_test.py);
#     with no path argument (or with --changed-only and no path argument) it runs the configured suite.
#   - pytest exit code 5 (no tests collected) is SKIP, not FAIL.
#   - Exits non-zero when any step fails.
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load all-in-one library
# shellcheck source=../lib/all.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../lib/all.sh"

#######################################
# Global variables
#######################################
VERBOSE=false
QUIET=false
FIX_MODE=false
CHANGED_ONLY=false
SKIP_TESTS=false
# Every positional path (directories, .py, or .pyi files)
TARGET_PATHS=()
# Paths handed to ruff ("." when no path is given)
RUFF_TARGETS=()
# Check results: PASS, FAIL, or SKIP, with an optional "|detail"
RUFF_CHECK_STATUS="SKIP"
RUFF_FORMAT_STATUS="SKIP"
PYTEST_STATUS="SKIP"
EXIT_CODE=0

#######################################
# show_usage: Display script usage information
#
# Description:
#   Displays usage information for the script, including options and examples
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Writes to stdout
#
# Returns:
#   None (exits 0)
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << EOF
Usage: $(basename "$0") [options] [path ...]

Description: Python lint, format, and test validation (ruff check, ruff format, pytest)

Options:
  -h, --help         Display this help message
  -v, --verbose      Enable verbose output (INFO logs)
  -q, --quiet        Suppress section banners and INFO logs (errors and the final result stay; cannot be combined with -v)
  -f, --fix          Apply ruff check --fix and ruff format in place
      --changed-only Check only .py/.pyi files with uncommitted git changes (staged, unstaged, untracked);
                     path arguments narrow the set; exits 0 when none changed
      --skip-tests   Skip pytest

Arguments:
  path               Directory, .py, or .pyi file to check, repeatable (optional)
                     Default: the current directory
                     pytest receives only directories and test files (test_*.py, *_test.py)

Examples:
  $(basename "$0")                      # Check the current directory
  $(basename "$0") -f src tests         # Fix lint and format issues under src and tests
  $(basename "$0") --changed-only       # Only files with git changes
  $(basename "$0") --skip-tests src     # Lint and format only
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Description:
#   Parses command line arguments and sets global variables accordingly
#
# Globals:
#   VERBOSE, QUIET, FIX_MODE, CHANGED_ONLY, SKIP_TESTS - Option flags
#   TARGET_PATHS - Every positional path
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   Error message to stderr on invalid input
#
# Returns:
#   None (exits non-zero on invalid input)
#
# Usage:
#   parse_arguments "$@"
#
#######################################
function parse_arguments {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h | --help)
                show_usage
                ;;
            -v | --verbose)
                VERBOSE=true
                shift
                ;;
            -q | --quiet)
                QUIET=true
                shift
                ;;
            -f | --fix)
                FIX_MODE=true
                shift
                ;;
            --changed-only)
                CHANGED_ONLY=true
                shift
                ;;
            --skip-tests)
                SKIP_TESTS=true
                shift
                ;;
            -*)
                error_exit "Unknown option: $1"
                ;;
            *)
                TARGET_PATHS+=("$1")
                shift
                ;;
        esac
    done
    if [[ $QUIET == "true" && $VERBOSE == "true" ]]; then
        error_exit "--quiet and --verbose cannot be combined"
    fi
    local path
    for path in ${TARGET_PATHS[@]+"${TARGET_PATHS[@]}"}; do
        if [[ ! -e $path ]]; then
            error_exit "Target path does not exist: $path"
        fi
        if [[ -f $path && $path != *.py && $path != *.pyi ]]; then
            error_exit "Target is not a directory or Python file: $path"
        fi
    done
}

#######################################
# run_pytest: Run pytest on the directories and test files among the path arguments
#
# Globals:
#   TARGET_PATHS - Positional paths (empty means the configured suite)
#   PYTEST_STATUS - Set to PASS, FAIL, or SKIP|reason
#   EXIT_CODE - Set to 1 on failure
#
# Arguments:
#   None
#
# Outputs:
#   pytest output and logs to stdout/stderr
#
# Returns:
#   0 always (the result is recorded in globals)
#######################################
function run_pytest {
    echo_section "Running pytest"
    local -a targets=()
    local path base
    for path in ${TARGET_PATHS[@]+"${TARGET_PATHS[@]}"}; do
        base="$(basename "$path")"
        if [[ -d $path || $base == test_*.py || $base == *_test.py ]]; then
            targets+=("$path")
        fi
    done
    if [[ ${#TARGET_PATHS[@]} -gt 0 && ${#targets[@]} -eq 0 ]]; then
        log "INFO" "No directory or test file among the paths; skipping pytest"
        PYTEST_STATUS="SKIP|no test paths"
        return 0
    fi
    local rc=0
    pytest ${targets[@]+"${targets[@]}"} || rc=$?
    case $rc in
        0) PYTEST_STATUS="PASS" ;;
        5)
            # pytest exit code 5: no tests were collected
            log "WARN" "pytest collected no tests"
            PYTEST_STATUS="SKIP|no tests collected"
            ;;
        *)
            log "ERROR" "pytest failed (exit ${rc})"
            PYTEST_STATUS="FAIL|exit ${rc}"
            EXIT_CODE=1
            ;;
    esac
    return 0
}

#######################################
# run_ruff_check: Run ruff check (with --fix in fix mode)
#
# Globals:
#   FIX_MODE - Apply fixes when true
#   RUFF_TARGETS - Paths to check
#   RUFF_CHECK_STATUS - Set to PASS or FAIL
#   EXIT_CODE - Set to 1 on failure
#
# Arguments:
#   None
#
# Outputs:
#   ruff output and logs to stdout/stderr
#
# Returns:
#   0 always (the result is recorded in globals)
#######################################
function run_ruff_check {
    echo_section "Running ruff check"
    local -a args=(check)
    if [[ $FIX_MODE == "true" ]]; then
        args+=(--fix)
    fi
    # --force-exclude keeps the project's exclude settings for paths passed explicitly
    if ruff "${args[@]}" --force-exclude "${RUFF_TARGETS[@]}"; then
        RUFF_CHECK_STATUS="PASS"
    else
        log "ERROR" "ruff check found issues"
        RUFF_CHECK_STATUS="FAIL"
        EXIT_CODE=1
    fi
    return 0
}

#######################################
# run_ruff_format: Run ruff format (--check unless in fix mode)
#
# Globals:
#   FIX_MODE - Rewrite files when true
#   RUFF_TARGETS - Paths to format
#   RUFF_FORMAT_STATUS - Set to PASS or FAIL
#   EXIT_CODE - Set to 1 on failure
#
# Arguments:
#   None
#
# Outputs:
#   ruff output and logs to stdout/stderr
#
# Returns:
#   0 always (the result is recorded in globals)
#######################################
function run_ruff_format {
    echo_section "Running ruff format"
    local -a args=(format)
    if [[ $FIX_MODE != "true" ]]; then
        args+=(--check)
    fi
    if ruff "${args[@]}" --force-exclude "${RUFF_TARGETS[@]}"; then
        RUFF_FORMAT_STATUS="PASS"
    else
        log "ERROR" "ruff format found unformatted files"
        RUFF_FORMAT_STATUS="FAIL"
        EXIT_CODE=1
    fi
    return 0
}

#######################################
# main: Main process
#
# Description:
#   Parses arguments, checks dependencies, resolves targets, and runs every step in order
#
# Globals:
#   CHANGED_ONLY, QUIET, SKIP_TESTS, TARGET_PATHS, RUFF_TARGETS - Read and set
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   Tool output, logs, and the final VALIDATION_RESULT block
#
# Returns:
#   None (exits with EXIT_CODE)
#
# Usage:
#   main "$@"
#
#######################################
function main {
    parse_arguments "$@"
    if [[ $QUIET == "true" ]]; then
        # Quiet mode drops the section banners the library prints
        function echo_section { :; }
    fi
    local start_time
    start_time=$(date +%s)
    local -a required=(ruff)
    if [[ $SKIP_TESTS != "true" ]]; then
        required+=(pytest)
    fi
    require_dependencies "${required[@]}"

    if [[ $CHANGED_ONLY == "true" ]]; then
        mapfile -t RUFF_TARGETS < <(repo_emit_changed_paths '\.pyi?$' ${TARGET_PATHS[@]+"${TARGET_PATHS[@]}"})
        if [[ ${#RUFF_TARGETS[@]} -eq 0 ]]; then
            log "INFO" "--changed-only: no changed Python files"
            print_validation_result python 0 "changed_only=SKIP|no changed Python files" || true
            exit 0
        fi
    elif [[ ${#TARGET_PATHS[@]} -gt 0 ]]; then
        RUFF_TARGETS=("${TARGET_PATHS[@]}")
    else
        RUFF_TARGETS=(".")
    fi
    echo_section "Starting Python validation"
    log "INFO" "Ruff targets: ${RUFF_TARGETS[*]}"
    log "INFO" "Fix mode: $FIX_MODE"
    log "INFO" "Skip tests: $SKIP_TESTS"
    log "INFO" "Changed only: $CHANGED_ONLY"

    run_ruff_check
    run_ruff_format
    if [[ $SKIP_TESTS == "true" ]]; then
        PYTEST_STATUS="SKIP|--skip-tests"
    else
        run_pytest
    fi

    local elapsed=$(($(date +%s) - start_time))
    print_validation_result python "$elapsed" \
        "ruff_check=${RUFF_CHECK_STATUS}" \
        "ruff_format=${RUFF_FORMAT_STATUS}" \
        "pytest=${PYTEST_STATUS}" || true
    exit $EXIT_CODE
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
