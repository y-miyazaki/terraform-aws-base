#!/bin/bash
#######################################
# Description: Validation tool for GitHub Actions workflows using ORD-01 map order checks, actionlint, ghalint, and zizmor.
#
# Usage: ./validate.sh [options]
#   options:
#     -h, --help     Display this help message
#     -v, --verbose  Enable verbose output
#     -q, --quiet    Suppress non-error output (cannot be combined with -v)
#
# Design Rules:
#   - Use strict mode in scripts (set -euo pipefail) where appropriate
#   - Source common utilities from scripts/lib/all.sh (error_exit, log, etc.)
#   - Prefer quoting variables, local variables in functions and single responsibility
#   - Tests must be provided with Bats and run by this validator
#   - Exception to fail-closed: when zizmor cannot reach the GitHub API, it is retried with
#     --no-online-audits and a WARN is always logged (also with --quiet). ZIZMOR_OFFLINE=1 or
#     ZIZMOR_NO_ONLINE_AUDITS=1 selects offline or no-online-audits mode up front
#   - Every run past argument parsing ends with the VALIDATION_RESULT block on stderr
#     (also with --quiet); checks after the first failure are SKIP "not run"
#
# Dependencies:
#   - python3
#   - actionlint
#   - ghalint
#   - zizmor
#
# Examples:
#   ./scripts/validate.sh
#   ./scripts/validate.sh --verbose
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
VERBOSE=false
QUIET=false
CHANGED_ONLY=false
PATH_ARGS=()
# Result block state; -g keeps them global when the script is sourced inside a function
CHECK_NAMES=(yaml_map_order actionlint ghalint zizmor)
declare -gA CHECK_RESULTS=()
RUNNING_CHECK=""
START_TIME=0

#######################################
# Functions
#######################################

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
#   None
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << EOF
Usage: $0 [options] [paths or globs]

Validation tool for GitHub Actions workflows using ORD-01 map order checks, actionlint, ghalint, and zizmor.

Arguments:
  paths            One or more YAML files or directories (the shell expands globs), relative to the
                   current directory or absolute; they scope the ORD-01 check only (actionlint, ghalint,
                   and zizmor scan the whole repository)
                   (default: tracked .github/workflows and .github/actions YAML of the repository root)

Options:
  -h, --help          Display this help message
  -v, --verbose       Enable verbose output
  -q, --quiet         Suppress non-error output (cannot be combined with -v)
      --changed-only  Check only YAML files with uncommitted git changes (staged, unstaged, untracked)
                      in the ORD-01 scope; the other tools still scan the whole repository

Output:
  A final VALIDATION_RESULT block on stderr, also printed with --quiet

Examples:
  $0
  $0 --verbose
  $0 --changed-only
  $0 ci/workflows .github/actions/foo/action.yml
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Description:
#   Parses command line arguments and sets global variables
#
# Globals:
#   VERBOSE - Enable verbose output
#   QUIET - Suppress non-error output
#   CHANGED_ONLY - Set by --changed-only
#   PATH_ARGS - Absolute paths given by the caller
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if unknown options are provided or a given path does not exist or is not YAML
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
            --changed-only)
                CHANGED_ONLY=true
                shift
                ;;
            -*)
                error_exit "Unknown option: $1. Use -h for help."
                ;;
            *)
                [[ -e $1 ]] || error_exit "Path does not exist: $1"
                [[ -d $1 || $1 =~ \.ya?ml$ ]] || error_exit "Path is not a directory or YAML file: $1"
                PATH_ARGS+=("$(realpath "$1")")
                shift
                ;;
        esac
    done

    if [[ $QUIET == "true" && $VERBOSE == "true" ]]; then
        error_exit "--quiet and --verbose cannot be combined"
    fi
}

#######################################
# collect_yaml_map_order_targets: Collect workflow and action YAML paths for ORD-01
#
# Description:
#   Builds the file list for yaml_map_order.py. Default scope is tracked workflow
#   YAML plus action.yml files under .github/actions. Positional paths replace the
#   default scope with every YAML file under them. --changed-only keeps only files
#   with uncommitted git changes (staged, unstaged, untracked), narrowed by paths.
#
# Globals:
#   CHANGED_ONLY - Keep only files with uncommitted git changes
#   PATH_ARGS - Absolute paths that scope the check (empty = default scope)
#
# Arguments:
#   $1 - Name reference to output array
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   local -a targets=()
#   collect_yaml_map_order_targets targets
#
#######################################
function collect_yaml_map_order_targets {
    # shellcheck disable=SC2178 # nameref to caller array by name
    local -n _out=$1
    local file pattern repo_root path in_scope
    local -a candidates=()

    _out=()
    repo_root="$(resolve_repository_root)"

    if [[ ${CHANGED_ONLY} == true ]]; then
        # shortcut: HEAD-based diff needs one commit, a repository without commits sees only untracked files
        while IFS= read -r file; do
            [[ -f "${repo_root}/${file}" ]] && candidates+=("${repo_root}/${file}")
        done < <(cd "${repo_root}" && {
            # core.quotePath=false: git's default quoting turns a non-ASCII path into a name that matches no file
            git -c core.quotePath=false diff --name-only HEAD 2> /dev/null || true
            git -c core.quotePath=false ls-files --others --exclude-standard
        } | LC_ALL=C sort -u)
        if [[ ${#PATH_ARGS[@]} -eq 0 ]]; then
            pattern='^\.github/(workflows/.*\.(ya?ml)|actions/.*/action\.(ya?ml))$'
        else
            pattern='\.ya?ml$'
        fi
        for file in ${candidates[@]+"${candidates[@]}"}; do
            [[ ${file#"${repo_root}"/} =~ ${pattern} ]] || continue
            in_scope=true
            if [[ ${#PATH_ARGS[@]} -gt 0 ]]; then
                in_scope=false
                for path in "${PATH_ARGS[@]}"; do
                    [[ ${file} == "${path}" || ${file} == "${path}"/* ]] && in_scope=true
                done
            fi
            [[ ${in_scope} == true ]] && _out+=("${file}")
        done
        return 0
    fi

    if [[ ${#PATH_ARGS[@]} -gt 0 ]]; then
        while IFS= read -r file; do
            [[ -n ${file} ]] && _out+=("${file}")
        done < <(find "${PATH_ARGS[@]}" -type f \( -name '*.yml' -o -name '*.yaml' \) 2> /dev/null | LC_ALL=C sort -u)
        return 0
    fi

    pattern='^\.github/(workflows/.*\.(ya?ml)|actions/.*/action\.(ya?ml))$'
    while IFS= read -r file; do
        [[ -z ${file} ]] && continue
        if [[ ${file} =~ ${pattern} ]]; then
            _out+=("${repo_root}/${file}")
        fi
    done < <(cd "${repo_root}" && repo_emit_tracked_paths '\.(ya?ml)$')
}

#######################################
# is_zizmor_online_audit_failure: Detect GitHub API connectivity failures
#
# Description:
#   Returns success when zizmor failed before producing findings because an
#   online audit could not reach the GitHub API (for example impostor-commit).
#
# Globals:
#   None
#
# Arguments:
#   $1 - result: Captured zizmor stdout/stderr
#
# Outputs:
#   None
#
# Returns:
#   0 when the failure looks like an online-audit connectivity issue, 1 otherwise
#
# Usage:
#   is_zizmor_online_audit_failure "$result"
#
#######################################
function is_zizmor_online_audit_failure {
    local result="$1"

    if ! grep -q 'fatal: no audit was performed' <<< "$result"; then
        return 1
    fi

    if grep -qE 'request error while accessing GitHub API|couldn'\''t list tags for|tcp connect error|Connection timed out|client error \(Connect\)' <<< "$result"; then
        return 0
    fi

    return 1
}

#######################################
# print_result: Print the VALIDATION_RESULT block (EXIT trap)
#
# Globals:
#   CHECK_NAMES, CHECK_RESULTS, RUNNING_CHECK, START_TIME - Read
#
# Arguments:
#   $1 - Exit status of the run
#
# Outputs:
#   VALIDATION_RESULT block on stderr
#
# Returns:
#   None
#
#######################################
function print_result {
    local exit_code="$1" name tool found=false
    local specs=()

    if ((exit_code != 0)); then
        if [[ -n $RUNNING_CHECK ]]; then
            CHECK_RESULTS[$RUNNING_CHECK]="FAIL"
        else
            # Stopped before any check: blame the missing tools so the block never reads PASS
            for name in "${CHECK_NAMES[@]}"; do
                tool="${name/yaml_map_order/python3}"
                if ! command -v "$tool" > /dev/null 2>&1; then
                    CHECK_RESULTS[$name]="FAIL|${tool} not installed"
                    found=true
                fi
            done
            if [[ $found == false ]]; then
                CHECK_RESULTS[${CHECK_NAMES[0]}]="FAIL|validation did not start"
            fi
        fi
    fi

    for name in "${CHECK_NAMES[@]}"; do
        specs+=("${name}=${CHECK_RESULTS[$name]:-SKIP|not run}")
    done
    print_validation_result github-actions "$((SECONDS - START_TIME))" "${specs[@]}" || true
}

#######################################
# resolve_repository_root: Return the git repository root directory
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Repository root path on stdout
#
# Returns:
#   0 on success
#
# Usage:
#   repo_root="$(resolve_repository_root)"
#
#######################################
function resolve_repository_root {
    git rev-parse --show-toplevel 2> /dev/null || pwd
}

#######################################
# run_check: Run one check and record its result for the VALIDATION_RESULT block
#
# Globals:
#   CHECK_RESULTS, RUNNING_CHECK - Written
#
# Arguments:
#   $1 - Check name
#   $2 - Check function (exits non-zero on failure)
#
# Outputs:
#   None
#
# Returns:
#   None
#
#######################################
function run_check {
    RUNNING_CHECK="$1"
    "$2"
    # A check that already recorded SKIP or WARN keeps it
    : "${CHECK_RESULTS[$1]:=PASS}"
    RUNNING_CHECK=""
}

#######################################
# validate_actionlint: Validate workflows with actionlint
#
# Description:
#   Runs actionlint to validate workflow syntax and best practices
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
#   0 on success, 1 on failure
#
# Usage:
#   validate_actionlint
#
#######################################
function validate_actionlint {
    echo_section "Running actionlint"
    local start_time repo_root
    start_time=$(date +%s)
    repo_root="$(git rev-parse --show-toplevel 2> /dev/null || pwd)"

    if [[ $VERBOSE == true ]]; then
        log INFO "Validating workflow syntax and best practices with actionlint (repo root: ${repo_root})"
    fi

    # actionlint loads .github/actionlint.yaml from the repository root; running
    # from the skill directory otherwise misses path-specific ignore rules.
    if ! (cd "${repo_root}" && actionlint); then
        error_exit "actionlint validation failed"
    fi

    end_echo_section "actionlint completed" "$start_time"
}

#######################################
# validate_ghalint: Validate workflows with ghalint
#
# Description:
#   Runs ghalint to validate workflow security and configuration. ghalint takes no path
#   argument (`ghalint run [options]`): it always validates .github/workflows of the
#   directory it runs in, so it runs from the repository root and a workflows directory
#   the caller passed does not scope it.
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
#   0 on success, 1 on failure
#
# Usage:
#   validate_ghalint
#
#######################################
function validate_ghalint {
    echo_section "Running ghalint"
    local start_time repo_root
    start_time=$(date +%s)
    repo_root="$(resolve_repository_root)"

    if [[ $VERBOSE == true ]]; then
        log INFO "Validating workflow security and configuration with ghalint"
    fi

    if ! (cd "${repo_root}" && ghalint run); then
        error_exit "ghalint validation failed"
    fi

    end_echo_section "ghalint completed" "$start_time"
}

#######################################
# validate_yaml_map_key_order: Validate alphabetical map key order (ORD-01)
#
# Description:
#   Runs yaml_map_order.py check against workflow and action YAML files.
#
# Globals:
#   VERBOSE - Enable verbose output
#   None
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   validate_yaml_map_key_order
#
#######################################
function validate_yaml_map_key_order {
    echo_section "Checking YAML map key order (ORD-01)"
    local start_time checker
    local -a targets=()
    start_time=$(date +%s)
    checker="${SCRIPT_DIR}/lib/yaml_map_order.py"

    validate_file_exists "${checker}" "YAML map order checker"
    collect_yaml_map_order_targets targets

    if [[ ${#targets[@]} -eq 0 ]]; then
        if [[ $VERBOSE == true ]]; then
            log INFO "No workflow or action YAML files found for ORD-01 check"
        fi
        local reason="no YAML files to check"
        if [[ $CHANGED_ONLY == true ]]; then
            reason="no changed YAML files"
        fi
        CHECK_RESULTS[yaml_map_order]="SKIP|${reason}"
        end_echo_section "ORD-01 check completed" "$start_time"
        return 0
    fi

    if [[ $VERBOSE == true ]]; then
        log INFO "Checking ${#targets[@]} YAML file(s) for alphabetical map key order"
    fi

    if ! python3 "${checker}" check "${targets[@]}"; then
        error_exit "YAML map key order validation failed (ORD-01)"
    fi

    end_echo_section "ORD-01 check completed" "$start_time"
}

#######################################
# validate_zizmor: Scan workflows with zizmor
#
# Description:
#   Runs zizmor to scan for GitHub Actions security issues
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
#   0 on success, 1 on failure
#
# Usage:
#   validate_zizmor
#
#######################################
function validate_zizmor {
    echo_section "Running zizmor"
    local start_time
    start_time=$(date +%s)

    if [[ $VERBOSE == true ]]; then
        log INFO "Scanning for GitHub Actions security issues with zizmor"
    fi

    local repo_root result exit_code zizmor_args=()
    repo_root="$(resolve_repository_root)"

    if [[ ${ZIZMOR_OFFLINE:-} == 1 || ${ZIZMOR_OFFLINE:-} == true ]]; then
        zizmor_args+=(--offline)
    elif [[ ${ZIZMOR_NO_ONLINE_AUDITS:-} == 1 || ${ZIZMOR_NO_ONLINE_AUDITS:-} == true ]]; then
        zizmor_args+=(--no-online-audits)
    fi

    set +e
    result=$(zizmor "${zizmor_args[@]}" "$repo_root" 2>&1)
    exit_code=$?
    set -e

    if ((exit_code != 0)) \
        && ((${#zizmor_args[@]} == 0)) \
        && is_zizmor_online_audit_failure "$result"; then
        log WARN "zizmor online audits unavailable; retrying with --no-online-audits"
        set +e
        result=$(zizmor --no-online-audits "$repo_root" 2>&1)
        exit_code=$?
        set -e
        CHECK_RESULTS[zizmor]="WARN|online audits skipped: GitHub API unreachable"
    fi

    if ((exit_code != 0)); then
        echo "$result" >&2
        error_exit "zizmor validation failed"
    fi

    if [[ $VERBOSE == true ]] && [[ -n $result ]]; then
        echo "$result"
    fi

    end_echo_section "zizmor completed" "$start_time"
}

#######################################
# Main script
#######################################

#######################################
# main: Main process
#
# Description:
#   Main process for GitHub Actions validation
#
# Globals:
#   VERBOSE - Enable verbose output
#   QUIET - Suppress non-error output
#   None
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   main "$@"
#
#######################################
function main {
    parse_arguments "$@"

    START_TIME=$SECONDS
    trap 'print_result $?' EXIT

    if [[ $QUIET == true ]]; then
        # Quiet mode drops the section banners the library prints
        function echo_section { :; }
        function end_echo_section { :; }
    fi

    # Validate required dependencies
    require_dependencies "python3" "actionlint" "ghalint" "zizmor"

    # Run validations
    echo_section "Starting GitHub Actions Validation"

    run_check yaml_map_order validate_yaml_map_key_order
    run_check actionlint validate_actionlint
    run_check ghalint validate_ghalint
    run_check zizmor validate_zizmor

    echo_section "All validations completed successfully"

    if [[ $QUIET == false ]]; then
        log INFO "GitHub Actions workflows are valid and secure"
    fi
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
