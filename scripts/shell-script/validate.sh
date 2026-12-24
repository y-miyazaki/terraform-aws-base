#!/bin/bash
#######################################
# Description:
#   Comprehensive validation tool for shell scripts in the workspace.
#
# Usage:
#   bash scripts/shell-script/validate.sh [OPTIONS] [path1 path2 ...]
#
# Design Rules:
#   - Use strict mode (set -euo pipefail) where appropriate
#   - Source shared helpers from scripts/lib/all.sh
#   - Bats suites live under test/bats/; scope with --tests or skip with --skip-tests
#
# Output:
#   Validation results to stdout; exit 0 when all checks pass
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
AUTO_FIX=false
QUIET=false
CHECK_FUNCTION_DOCS=false
# Repository root (parent of scripts/)
WORKSPACE_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
# Positional paths limiting shell-script discovery (empty = workspace root)
SEARCH_PATHS=()
# True when SEARCH_PATHS is user-provided (not default workspace root)
IS_SCOPED=false
# Paths from --tests limiting Bats discovery (empty = test/bats, or every .bats file when absent)
TEST_PATHS=()
# True when only --tests is given (skip shell-script validation)
SKIP_SCRIPTS=false
# True when --skip-tests is given (skip Bats execution)
SKIP_TESTS=false
# True when --changed-only is given (limit to files with uncommitted git changes)
CHANGED_ONLY=false
# Root under which Bats suites mirror script paths (scripts/a/b.sh -> test/bats/scripts/a/b.bats);
# override with the BATS_MIRROR_ROOT environment variable
BATS_MIRROR_ROOT="${BATS_MIRROR_ROOT:-test/bats}"

# Counters for statistics
TOTAL_SCRIPTS=0
PASSED_SCRIPTS=0
FAILED_SCRIPTS=0
WARNINGS_COUNT=0

# Arrays for tracking results
declare -a PASSED_SCRIPTS_LIST=()
declare -a FAILED_SCRIPTS_LIST=()
declare -a WARNING_SCRIPTS_LIST=()
declare -a BATS_FAILED_TESTS=()
BATS_SUMMARY=""
BATS_EXIT_CODE=0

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
Usage: $(basename "$0") [options] [path1 path2 ...]

Description: Comprehensive validation tool for all shell scripts in the workspace.

Options:
  -h, --help     Display this help message
  -v, --verbose  Enable verbose output and detailed analysis
  -f, --fix      Auto-fix issues where possible (formatting, permissions)
  -q, --quiet    Suppress non-error output (only show summary; cannot be combined with -v)
  -c, --check-function-docs
                 (-d is a deprecated alias; -d is reserved for --dry-run in the other validate scripts)
                 Opt-in: enforce Google Shell Style Guide function headers with
                 explicit Globals/Arguments/Outputs/Returns (None when N/A).
                 Also checks top-level function order (G-03): show_usage,
                 parse_arguments, a-z, main (detection only).
                 See https://google.github.io/styleguide/shellguide.html#s4.2-function-comments
  -t, --tests PATH
                 Limit Bats tests to PATH (directory or .bats file; repeatable).
                 Omit to run <root>/test/bats when it exists, otherwise every .bats file under <root>.
      --skip-tests
                 Skip Bats test execution.
      --changed-only
                 Validate only shell scripts (.sh, or executable with a shell shebang) with uncommitted git changes (staged, unstaged, untracked);
                 positional paths narrow the set. Without --tests, runs the Bats suites paired with
                 those scripts (test/bats/<script path>.bats) and the changed .bats files.

Design Rules:
  - Use 'set -euo pipefail' in scripts where appropriate
  - Source shared helpers from scripts/lib/all.sh (error_exit, log, require_dependencies)
  - Prefer quoting variables and using local variables in functions
  - Keep functions small and single-responsibility

Dependencies:
  - bash (POSIX bash, /bin/bash)
  - shellcheck (for static analysis)
  - shfmt (for formatting)
  - bats or bats-core (for Bats tests)

Features:
  - Recursive script discovery
  - Syntax validation (bash -n)
  - Shellcheck static analysis
  - Permission validation
  - Shebang validation

Arguments:
  path1 path2 ...  Optional paths to limit shell-script validation (directory or .sh file).
                   Omit to validate all shell scripts in the workspace.

Examples:
  $(basename "$0")                                                # Full script + test validation
  $(basename "$0") scripts/lib                                    # Validate scripts/lib (tests: full suite)
  $(basename "$0") scripts/lib --tests test/bats/scripts/lib      # Scripts + scoped Bats tree
  $(basename "$0") --tests test/bats/github-actions               # Tests only
  $(basename "$0") --tests test/bats/scripts/lib/common.bats      # Single Bats file
  $(basename "$0") scripts/lib --skip-tests                       # Scripts only
  $(basename "$0") --changed-only                                 # Only git-changed scripts and Bats suites
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Description:
#   Parses command line arguments and options
#
# Globals:
#   VERBOSE - Enable verbose output
#   AUTO_FIX - Enable auto-fix mode
#   QUIET - Suppress non-error output
#   CHECK_FUNCTION_DOCS - Enable function doc block section checks
#   TEST_PATHS - Optional test paths from --tests
#   SKIP_TESTS - Skip Bats test execution
#   SKIP_SCRIPTS - Skip shell-script validation
#   CHANGED_ONLY - Limit scripts and Bats suites to uncommitted git changes
#   SEARCH_PATHS - Replaced by the changed scripts when CHANGED_ONLY is set
#   TEST_PATHS - Filled with paired and changed suites when CHANGED_ONLY is set without --tests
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
        case $1 in
            -h | --help)
                show_usage
                ;;
            -v | --verbose)
                VERBOSE=true
                shift
                ;;
            -f | --fix)
                AUTO_FIX=true
                shift
                ;;
            -q | --quiet)
                QUIET=true
                shift
                ;;
            -c | --check-function-docs)
                CHECK_FUNCTION_DOCS=true
                shift
                ;;
            -d)
                # Deprecated alias: -d means --dry-run in the other scripts
                custom_log "WARN" "-d is deprecated for --check-function-docs; use -c or --check-function-docs"
                CHECK_FUNCTION_DOCS=true
                shift
                ;;
            -t | --tests)
                if [[ $# -lt 2 ]]; then
                    error_exit "Option $1 requires a path argument"
                fi
                TEST_PATHS+=("$2")
                shift 2
                ;;
            --skip-tests)
                SKIP_TESTS=true
                shift
                ;;
            --changed-only)
                CHANGED_ONLY=true
                shift
                ;;
            -*)
                error_exit "Unknown option: $1"
                ;;
            *)
                SEARCH_PATHS+=("$1")
                shift
                ;;
        esac
    done

    if [[ $QUIET == "true" && $VERBOSE == "true" ]]; then
        error_exit "--quiet and --verbose cannot be combined"
    fi

    if [[ $CHANGED_ONLY != "true" ]]; then
        # A typo must not pass by checking nothing: every user-given path has to resolve
        local user_path
        local -a user_paths=(${SEARCH_PATHS[@]+"${SEARCH_PATHS[@]}"})
        # --tests paths are not used when tests are skipped
        if [[ $SKIP_TESTS != "true" ]]; then
            user_paths+=(${TEST_PATHS[@]+"${TEST_PATHS[@]}"})
        fi
        # Synced skill copies derive WORKSPACE_ROOT from their own location, so a path that only
        # exists relative to the repository root of the current directory selects that root
        local repo_root=""
        repo_root="$(git rev-parse --show-toplevel 2> /dev/null || true)"
        if [[ -n $repo_root && $repo_root != "$WORKSPACE_ROOT" ]]; then
            for user_path in ${user_paths[@]+"${user_paths[@]}"}; do
                if [[ $user_path != /* && ! -e "${WORKSPACE_ROOT}/${user_path}" && -e "${repo_root}/${user_path}" ]]; then
                    WORKSPACE_ROOT="$repo_root"
                    break
                fi
            done
        fi
        for user_path in ${user_paths[@]+"${user_paths[@]}"}; do
            if [[ ! -e "$(resolve_user_search_path "$user_path")" ]]; then
                error_exit "Path does not exist: $user_path"
            fi
        done
    fi

    if [[ $CHANGED_ONLY == "true" ]]; then
        # Discovery resolves paths against WORKSPACE_ROOT; synced skill copies derive it from
        # their own location, so use the repository root of the current directory when there is one
        local repo_root
        repo_root="$(git rev-parse --show-toplevel 2> /dev/null || true)"
        if [[ -n $repo_root ]]; then
            WORKSPACE_ROOT="$repo_root"
        fi
        pushd "$WORKSPACE_ROOT" > /dev/null || error_exit "Cannot change directory to $WORKSPACE_ROOT"
        local -a scopes=()
        local scope
        if [[ ${#SEARCH_PATHS[@]} -gt 0 ]]; then
            scopes=("${SEARCH_PATHS[@]}")
            for scope in "${scopes[@]}"; do
                if [[ ! -e $scope ]]; then
                    error_exit "Path does not exist: $scope"
                fi
            done
        fi
        mapfile -t SEARCH_PATHS < <(find_changed_shell_scripts ${scopes[@]+"${scopes[@]}"})
        if [[ ${#SEARCH_PATHS[@]} -eq 0 ]]; then
            SKIP_SCRIPTS=true
            custom_log "INFO" "--changed-only: no changed shell scripts"
        fi
        if [[ ${#TEST_PATHS[@]} -eq 0 && $SKIP_TESTS != "true" ]]; then
            # Suites paired with the changed scripts, plus changed suites (narrowed by the same scopes)
            local -a changed_bats=()
            mapfile -t changed_bats < <(repo_emit_changed_paths '\.bats$' ${scopes[@]+"${scopes[@]}"})
            mapfile -t TEST_PATHS < <(
                {
                    find_paired_bats_tests ${SEARCH_PATHS[@]+"${SEARCH_PATHS[@]}"}
                    printf '%s\n' ${changed_bats[@]+"${changed_bats[@]}"}
                } | sed '/^$/d' | sort -u
            )
            if [[ ${#TEST_PATHS[@]} -eq 0 ]]; then
                SKIP_TESTS=true
                custom_log "INFO" "--changed-only: no changed Bats suites"
            fi
        fi
        popd > /dev/null || true
    fi

    if [[ ${#SEARCH_PATHS[@]} -eq 0 && ${#TEST_PATHS[@]} -gt 0 ]]; then
        SKIP_SCRIPTS=true
    fi
}

#######################################

#######################################
# analyze_functions: Function to analyze script functions
#
# Description:
#   Function to analyze script functions
#
# Globals:
#   VERBOSE - Enable verbose output
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   analyze_functions "/path/to/script.sh"
#
#######################################
function analyze_functions {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    if [[ $VERBOSE != "true" ]]; then
        return 0
    fi

    custom_log "DEBUG" "Analyzing functions in: $script_name"

    local functions
    functions=$(grep -n "^function\|^[a-zA-Z_][a-zA-Z0-9_]*\s*()" "$script" 2> /dev/null | head -10 || true)

    if [[ -n $functions ]]; then
        custom_log "INFO" "Functions found in $script_name:"
        echo "$functions" | while IFS= read -r func; do
            echo "  $func"
        done
    else
        custom_log "DEBUG" "No functions found in: $script_name"
    fi
}

#######################################

#######################################
# auto_fix_formatting: Function to auto-fix script formatting with shfmt
#
# Description:
#   Function to auto-fix script formatting with shfmt
#
# Globals:
#   AUTO_FIX - Enable auto-fix mode
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   auto_fix_formatting "/path/to/script.sh"
#
#######################################
function auto_fix_formatting {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    if [[ $AUTO_FIX != "true" ]]; then
        return 0
    fi

    custom_log "DEBUG" "Auto-fixing formatting for: $script_name"

    if command -v shfmt &> /dev/null; then
        if shfmt -w -s -i 4 -ci -bn -sr "$script" 2> /dev/null; then
            custom_log "INFO" "✅ Formatted with shfmt: $script_name"
            return 0
        else
            custom_log "WARN" "⚠️  shfmt formatting failed: $script_name"
            return 1
        fi
    else
        custom_log "DEBUG" "shfmt not available, skipping formatting: $script_name"
        return 0
    fi
}

#######################################

#######################################
# auto_fix_function_doc_order: Reorder function doc sections when auto-fix is enabled
#
# Description:
#   Invokes fix_function_doc_order.sh to normalize section order before validation.
#
# Globals:
#   AUTO_FIX - Enable auto-fix mode
#   CHECK_FUNCTION_DOCS - Enable function doc block section checks
#   SCRIPT_DIR - Directory containing helper scripts
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   auto_fix_function_doc_order "/path/to/script.sh"
#
#######################################
function auto_fix_function_doc_order {
    local script="$1"

    if [[ $AUTO_FIX != "true" ]] || [[ $CHECK_FUNCTION_DOCS != "true" ]]; then
        return 0
    fi

    if [[ $script == *.bats ]]; then
        return 0
    fi

    if [[ ! -f "${SCRIPT_DIR}/fix_function_doc_order.sh" ]]; then
        custom_log "DEBUG" "fix_function_doc_order.sh not found; skipping doc reorder"
        return 0
    fi

    if bash "${SCRIPT_DIR}/fix_function_doc_order.sh" -q "$script"; then
        custom_log "DEBUG" "Function doc order normalized: $(basename "$script")"
    else
        custom_log "WARN" "Function doc reorder failed: $(basename "$script")"
        return 1
    fi
}

#######################################

#######################################
# auto_fix_shellcheck: Function to auto-fix shellcheck issues
#
# Description:
#   Function to auto-fix shellcheck issues
#
# Globals:
#   AUTO_FIX - Enable auto-fix mode
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   auto_fix_shellcheck "/path/to/script.sh"
#
#######################################
function auto_fix_shellcheck {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    if [[ $AUTO_FIX != "true" ]]; then
        return 0
    fi

    custom_log "DEBUG" "Auto-fixing shellcheck issues for: $script_name"

    # Get shellcheck suggestions in diff format for auto-fixable issues
    local shellcheck_fixes
    if shellcheck_fixes=$(shellcheck -e SC1091 -f diff "$script" 2> /dev/null); then
        if [[ -n $shellcheck_fixes ]]; then
            # Apply the diff patches
            if echo "$shellcheck_fixes" | patch -p1 --silent 2> /dev/null; then
                custom_log "INFO" "✅ Applied shellcheck fixes: $script_name"
                return 0
            else
                custom_log "WARN" "⚠️  Failed to apply shellcheck fixes: $script_name"
                return 1
            fi
        fi
    fi

    return 0
}

#######################################

#######################################
# check_complexity: Function to check script complexity
#
# Description:
#   Function to check script complexity
#
# Globals:
#   VERBOSE - Enable verbose output
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   check_complexity "/path/to/script.sh"
#
#######################################
function check_complexity {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    if [[ $VERBOSE != "true" ]]; then
        return 0
    fi

    custom_log "DEBUG" "Checking complexity for: $script_name"

    local line_count
    line_count=$(wc -l < "$script" 2> /dev/null)

    local function_count
    function_count=$(grep -c "^function\|^[a-zA-Z_][a-zA-Z0-9_]*\s*()" "$script" 2> /dev/null || true)
    function_count="${function_count:-0}"

    local complexity_score=0

    # Line count scoring
    if [[ $line_count -gt 500 ]]; then
        complexity_score=$((complexity_score + 3))
    elif [[ $line_count -gt 200 ]]; then
        complexity_score=$((complexity_score + 2))
    elif [[ $line_count -gt 100 ]]; then
        complexity_score=$((complexity_score + 1))
    fi

    # Function count scoring
    if [[ $function_count -gt 20 ]]; then
        complexity_score=$((complexity_score + 2))
    elif [[ $function_count -gt 10 ]]; then
        complexity_score=$((complexity_score + 1))
    fi

    custom_log "INFO" "Complexity analysis for $script_name:"
    custom_log "INFO" "  Lines: $line_count, Functions: $function_count, Score: $complexity_score"

    if [[ $complexity_score -ge 4 ]]; then
        custom_log "WARN" "  High complexity script detected"
    fi
}

#######################################

#######################################
# collect_bats_failures_from_tap: Populate BATS_FAILED_TESTS from TAP output
#
# Description:
#   Parses bats TAP-format output and records failing tests.
#
# Globals:
#   BATS_FAILED_TESTS - Populated with "file: test name" entries
#   BATS_SUMMARY - Human-readable test count summary
#
# Arguments:
#   $1 - Path to captured bats TAP output file
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   collect_bats_failures_from_tap "/tmp/bats.out"
#
#######################################
function collect_bats_failures_from_tap {
    local output_file="$1"
    local current_test=""
    local current_file=""
    local ok_count=0
    local fail_count=0
    local skip_count=0
    local total_count=0

    BATS_FAILED_TESTS=()
    BATS_SUMMARY=""

    while IFS= read -r line || [[ -n $line ]]; do
        case "$line" in
            1..*)
                total_count="${line#1..}"
                ;;
            ok\ *)
                ok_count=$((ok_count + 1))
                if [[ $line == *"# skip"* ]]; then
                    skip_count=$((skip_count + 1))
                fi
                ;;
            not\ ok\ *)
                fail_count=$((fail_count + 1))
                current_test="${line#not ok }"
                current_test="${current_test#* }"
                ;;
            \#\ \(in\ test\ file\ *)
                current_file="${line#\# (in test file }"
                current_file="${current_file%%, line*}"
                if [[ -n $current_test && -n $current_file ]]; then
                    BATS_FAILED_TESTS+=("${current_file}: ${current_test}")
                    current_test=""
                fi
                ;;
        esac
    done < "$output_file"

    if [[ $total_count -gt 0 ]]; then
        if [[ $fail_count -eq 0 ]]; then
            if [[ $skip_count -gt 0 ]]; then
                BATS_SUMMARY="${total_count} tests, 0 failures, ${skip_count} skipped"
            else
                BATS_SUMMARY="${total_count} tests passed"
            fi
        else
            if [[ $skip_count -gt 0 ]]; then
                BATS_SUMMARY="${total_count} tests, ${fail_count} failures, ${skip_count} skipped"
            else
                BATS_SUMMARY="${total_count} tests, ${fail_count} failures"
            fi
        fi
    fi
}

#######################################

#######################################
# collect_bats_from_resolved_path: Collect Bats files for one --tests path
#
# Description:
#   Resolve a --tests PATH to zero or more .bats files (file or directory).
#
# Globals:
#   WORKSPACE_ROOT - Workspace root directory
#
# Arguments:
#   $1 - Resolved absolute path
#   $2 - Nameref to bats_files array
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   collect_bats_from_resolved_path "$resolved" bats_files
#
#######################################
function collect_bats_from_resolved_path {
    local resolved="$1"
    local -n _bats_files="$2"

    if [[ -f $resolved && $resolved == *.bats ]]; then
        _bats_files+=("$resolved")
        return 0
    fi

    if [[ -d $resolved ]]; then
        while IFS= read -r -d '' file; do
            _bats_files+=("$file")
        done < <(find "$resolved" -type f -name "*.bats" -print0 2> /dev/null)
        return 0
    fi

    custom_log "DEBUG" "No Bats tests found for path: $resolved" >&2
}

#######################################

#######################################
# custom_echo_section: Override echo_section for quiet mode support
#
# Description:
#   Override echo_section for quiet mode support
#
# Globals:
#   QUIET - Suppress non-error output
#
# Arguments:
#   $1 - Section title
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   custom_echo_section "Section Title"
#
#######################################
function custom_echo_section {
    if [[ $QUIET != "true" ]]; then
        echo_section "$1"
    fi
}

#######################################

#######################################
# custom_log: Override log function to handle warning counter and quiet mode
#
# Description:
#   Override log function to handle warning counter and quiet mode
#
# Globals:
#   QUIET - Suppress non-error output
#   WARNINGS_COUNT - Counter for warnings
#
# Arguments:
#   $1 - Log level
#   $2 - Message
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   custom_log "INFO" "Message"
#
#######################################
function custom_log {
    local level=$1
    local message=$2

    # Handle quiet mode
    if [[ $QUIET == "true" ]] && [[ $level == "INFO" || $level == "DEBUG" ]]; then
        return 0
    fi

    # Call the library log function
    log "$level" "$message"

    # Increment warning counter for WARN level
    if [[ $level == "WARN" ]]; then
        WARNINGS_COUNT=$((WARNINGS_COUNT + 1))
    fi
}

#######################################

#######################################
# extract_function_doc_block: Read doc comment block immediately above a function
#
# Description:
#   Returns lines from the nearest preceding separator through the line before
#   the function definition.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Script path
#   $2 - Function definition line number
#
# Outputs:
#   Doc block lines to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   extract_function_doc_block "/path/to/script.sh" 42
#
#######################################
function extract_function_doc_block {
    local script="$1"
    local func_line="$2"
    local i=$((func_line - 1))
    local end=$i
    local start=1
    local line

    while [[ $i -ge 1 ]]; do
        line="$(sed -n "${i}p" "$script")"
        if [[ -z ${line//[[:space:]]/} ]]; then
            i=$((i - 1))
            continue
        fi
        if [[ ${line} == "#######################################" ]]; then
            end=$i
            i=$((i - 1))
            break
        fi
        break
    done

    while [[ $i -ge 1 ]]; do
        line="$(sed -n "${i}p" "$script")"
        if [[ ${line} == "#######################################" ]]; then
            start=$i
            break
        fi
        i=$((i - 1))
    done

    sed -n "${start},${end}p" "$script"
}

#######################################

#######################################
# find_bats_tests: Function to find Bats tests in the repository
#
# Description:
#   Function to find Bats tests in the repository
#
# Globals:
#   WORKSPACE_ROOT - Workspace root directory
#   TEST_PATHS - Optional paths from --tests (empty = full suite)
#   SKIP_TESTS - When true, return no tests
#
# Arguments:
#   None
#
# Outputs:
#   Newline-separated .bats file paths to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   find_bats_tests
#
#######################################
function find_bats_tests {
    local bats_files=()
    local search_path=""
    local resolved_search_path=""

    if [[ $SKIP_TESTS == "true" ]]; then
        return 0
    fi

    if [[ ${#TEST_PATHS[@]} -gt 0 ]]; then
        for search_path in "${TEST_PATHS[@]}"; do
            resolved_search_path="$(resolve_user_search_path "$search_path")"
            collect_bats_from_resolved_path "$resolved_search_path" bats_files
        done
    else
        while IFS= read -r -d '' file; do
            bats_files+=("$file")
        done < <(find "$WORKSPACE_ROOT" -type f -name "*.bats" -print0 2> /dev/null)
    fi

    if [[ ${#bats_files[@]} -eq 0 ]]; then
        return 0
    fi

    printf '%s\n' "${bats_files[@]}" | sort -u
}

#######################################

#######################################
# find_changed_shell_scripts: List changed shell scripts, including extensionless shebang scripts
#
# Description:
#   Emits changed files that are *.sh, plus executable files without .sh whose first line is a
#   shell shebang (the same rule find_shell_scripts uses for a full run). bin/, dist/, build/ and
#   agent directories are included, as in a full run.
#
# Globals:
#   None
#
# Arguments:
#   $@ - Optional scope paths narrowing the changed files
#
# Outputs:
#   Script paths relative to the current directory, one per line
#
# Returns:
#   0 on success
#
# Usage:
#   mapfile -t scripts < <(find_changed_shell_scripts scripts/lib)
#
#######################################
function find_changed_shell_scripts {
    local file
    while IFS= read -r file; do
        [[ -z $file ]] && continue
        if [[ $file == *.sh ]]; then
            printf '%s\n' "$file"
        elif [[ -x $file ]] && has_shell_shebang "$file"; then
            printf '%s\n' "$file"
        fi
    done < <(REPO_PATHS_INCLUDE_BUILD_OUTPUT=true REPO_PATHS_INCLUDE_AGENTS=true repo_emit_changed_paths '' "$@")
}

#######################################
# find_paired_bats_tests: Find the Bats suites that mirror the given scripts
#
# Description:
#   Maps each script path a/b/c.sh to ${BATS_MIRROR_ROOT}/a/b/c.bats and emits those that exist.
#   Scripts that are not .sh files are ignored.
#
# Globals:
#   BATS_MIRROR_ROOT - Root under which suites mirror script paths
#   WORKSPACE_ROOT - Repository root used to check that the suite exists
#
# Arguments:
#   $@ - Script paths relative to the repository root
#
# Outputs:
#   Existing suite paths relative to the repository root, one per line
#
# Returns:
#   0 on success
#
# Usage:
#   find_paired_bats_tests scripts/lib/common.sh
#
#######################################
function find_paired_bats_tests {
    local script suite
    for script in "$@"; do
        [[ $script == *.sh ]] || continue
        script="${script#"${WORKSPACE_ROOT}"/}"
        suite="${BATS_MIRROR_ROOT}/${script%.sh}.bats"
        if [[ -f "${WORKSPACE_ROOT}/${suite}" ]]; then
            printf '%s\n' "$suite"
        fi
    done
}

#######################################
# find_shell_scripts: Function to find all shell scripts recursively
#
# Description:
#   Function to find all shell scripts recursively
#
# Globals:
#   SEARCH_PATHS - Array of search paths
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   List of shell script paths
#
# Usage:
#   find_shell_scripts
#
#######################################
function find_shell_scripts {
    local scripts=()

    for search_path in "${SEARCH_PATHS[@]}"; do
        local resolved_search_path
        if [[ $search_path == /* ]]; then
            resolved_search_path="$(normalize_path "$search_path")"
        else
            resolved_search_path="$(normalize_path "$WORKSPACE_ROOT/$search_path")"
        fi

        if [[ -f $resolved_search_path ]]; then
            # Direct file path specified
            custom_log "DEBUG" "Adding file: $resolved_search_path" >&2
            scripts+=("$resolved_search_path")
        elif [[ -d $resolved_search_path ]]; then
            # Send debug log to stderr to avoid interfering with function output
            custom_log "DEBUG" "Searching for scripts in: $resolved_search_path" >&2

            # Find files with .sh extension
            while IFS= read -r -d '' script; do
                # Double-check it's a file (not directory)
                if [[ -f $script ]]; then
                    scripts+=("$(normalize_path "$script")")
                fi
            done < <(find "$resolved_search_path" -type f -name "*.sh" -print0 2> /dev/null)

            # Find files with shell shebang but no .sh extension
            while IFS= read -r -d '' script; do
                if [[ -f $script ]] && has_shell_shebang "$script"; then
                    # Only add if not already in scripts array
                    local already_added=false
                    for existing in "${scripts[@]}"; do
                        if [[ $existing == "$script" ]]; then
                            already_added=true
                            break
                        fi
                    done
                    if [[ $already_added == "false" ]]; then
                        scripts+=("$(normalize_path "$script")")
                    fi
                fi
            done < <(find "$resolved_search_path" -type f ! -name "*.sh" -executable -print0 2> /dev/null)
        else
            # Send debug log to stderr
            custom_log "DEBUG" "Search path does not exist or is not a directory: $resolved_search_path" >&2
        fi
    done

    # Output only valid files, filtered again to ensure no directories slip through
    for script in "${scripts[@]}"; do
        if [[ -f $script && ! -d $script ]]; then
            echo "$script"
        fi
    done | sort -u
}

#######################################

#######################################
# format_function_doc_issue: Format a function doc issue for terminal navigation
#
# Description:
#   Emit a file:line: message for function doc validation failures.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Script path
#   $2 - Line number
#   $3 - Issue message
#
# Outputs:
#   file:line: message to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   format_function_doc_issue "$script" "$line_num" "missing function description line"
#
#######################################
function format_function_doc_issue {
    local script
    script="$(normalize_path "$1")"
    printf '%s:%s: %s' "$script" "$2" "$3"
}

#######################################

#######################################
# function_doc_section_issues: Report missing Google-style function doc sections
#
# Description:
#   Validates Globals, Arguments, Outputs, and Returns with explicit body lines.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Doc block text
#   $2 - Function signature reference (for error messages)
#
# Outputs:
#   Issue strings to stdout (one per line)
#
# Returns:
#   0 always
#
# Usage:
#   function_doc_section_issues "${doc_chunk}" "function foo {"
#
#######################################
function function_doc_section_issues {
    local doc_chunk="$1"
    local func_ref="$2"

    awk -v func_ref="${func_ref}" '
        BEGIN {
            n = split("Globals Arguments Outputs Returns", sections, " ")
        }
        {
            line_count++
            lines[line_count] = $0
        }
        function section_body_missing(sec,    i, in_sec) {
            in_sec = 0
            for (i = 1; i <= line_count; i++) {
                if (lines[i] ~ "^# " sec ":[[:space:]]*$") {
                    in_sec = 1
                    continue
                }
                if (in_sec == 1) {
                    if (lines[i] ~ /^# [A-Za-z][A-Za-z ]*:[[:space:]]*$/) {
                        return 1
                    }
                    if (lines[i] ~ /^#[[:space:]]+[^[:space:]#]/) {
                        return 0
                    }
                }
            }
            return 1
        }
        END {
            last_order = -1
            for (j = 1; j <= line_count; j++) {
                for (i = 1; i <= n; i++) {
                    sec = sections[i]
                    if (lines[j] ~ "^# " sec ":[[:space:]]*$") {
                        if (i <= last_order) {
                            print "sections out of order (expected Globals, Arguments, Outputs, Returns)"
                        }
                        last_order = i
                    }
                }
            }
            for (i = 1; i <= n; i++) {
                sec = sections[i]
                found = 0
                for (j = 1; j <= line_count; j++) {
                    if (lines[j] ~ "^# " sec ":[[:space:]]*$") {
                        found = 1
                        break
                    }
                }
                if (!found) {
                    print "missing " sec " section"
                    continue
                }
                if (section_body_missing(sec)) {
                    print sec " section has no body (use None)"
                }
            }
        }
    ' <<< "${doc_chunk}"
}

#######################################

#######################################
# generate_recommendations: Function to generate recommendations
#
# Description:
#   Function to generate recommendations
#
# Globals:
#   VERBOSE - Enable verbose output
#   FAILED_SCRIPTS - Counter for failed scripts
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   generate_recommendations
#
#######################################
function generate_recommendations {
    if [[ $VERBOSE != "true" ]]; then
        return 0
    fi

    custom_echo_section "Recommendations"

    echo "🔧 Improvement suggestions:"
    echo ""

    if [[ $FAILED_SCRIPTS -gt 0 ]]; then
        echo "🔨 To auto-fix common issues, run:"
        echo "  $(basename "$0") --fix"
        echo ""
    fi

    echo "📚 Best practices:"
    echo "  - Use 'set -euo pipefail' for strict error handling"
    echo "  - Quote variables to prevent word splitting"
    echo "  - Use local variables in functions"
    echo "  - Add comprehensive documentation headers"
    echo "  - Implement proper error handling and logging"
}

#######################################

#######################################
# generate_summary_report: Function to generate summary report
#
# Description:
#   Compose and print the end-of-run validation summary report.
#
# Globals:
#   TOTAL_SCRIPTS - Total scripts counter
#   PASSED_SCRIPTS - Passed scripts counter
#   FAILED_SCRIPTS - Failed scripts counter
#   WARNINGS_COUNT - Warnings counter
#   PASSED_SCRIPTS_LIST - List of passed scripts
#   FAILED_SCRIPTS_LIST - List of failed scripts
#   WARNING_SCRIPTS_LIST - List of warning scripts
#   BATS_FAILED_TESTS - Failing bats test entries
#   BATS_EXIT_CODE - Last bats exit code
#   BATS_SUMMARY - Human-readable bats summary line
#
# Arguments:
#   None
#
# Outputs:
#   Summary report to stdout
#
# Returns:
#   None
#
# Usage:
#   generate_summary_report
#
#######################################
function generate_summary_report {
    custom_echo_section "Validation Summary Report"
    print_summary_statistics
    print_summary_script_lists
    print_summary_bats_results
    print_summary_overall_result
}

#######################################

#######################################
# has_shell_shebang: Check whether a file starts with a shell shebang
#
# Description:
#   Single owner of the shebang rule shared by full discovery and --changed-only discovery.
#
# Globals:
#   None
#
# Arguments:
#   $1 - File path
#
# Outputs:
#   None
#
# Returns:
#   0 when the first line matches ^#!/.*sh, 1 otherwise
#
# Usage:
#   has_shell_shebang "bin/deploy"
#
#######################################
function has_shell_shebang {
    grep -q "^#!/.*sh" < <(head -1 "$1" 2> /dev/null)
}

#######################################
# normalize_path: Resolve a script path for stable reporting
#
# Description:
#   Return an absolute path for an existing file, or normalize a missing path.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Path to normalize
#
# Outputs:
#   Absolute path to stdout
#
# Returns:
#   0 on success, 1 when path is empty
#
# Usage:
#   normalize_path "/path/to/script.sh"
#
#######################################
function normalize_path {
    local path="$1"

    if [[ -z $path ]]; then
        return 1
    fi

    if [[ -e $path ]]; then
        realpath "$path"
        return 0
    fi

    local dir base
    dir="$(dirname "$path")"
    base="$(basename "$path")"
    if [[ -d $dir ]]; then
        printf '%s/%s' "$(realpath "$dir")" "$base"
    else
        realpath -m "$path"
    fi
}

#######################################

#######################################
# print_bats_output: Print bats results (full or failures-only)
#
# Description:
#   In verbose mode, prints full bats output. Otherwise prints only failing
#   test blocks and the final summary line.
#
# Globals:
#   VERBOSE - Enable verbose output
#   BATS_FAILED_TESTS - Populated with "file: test name" entries on failure
#   BATS_SUMMARY - Final "N tests, ..." summary line
#
# Arguments:
#   $1 - Path to captured bats TAP output file
#   $2 - Bats exit code
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   print_bats_output "/tmp/bats.out" 1
#
#######################################
function print_bats_output {
    local output_file="$1"
    local bats_exit="$2"

    collect_bats_failures_from_tap "$output_file"

    if [[ $VERBOSE == "true" ]]; then
        cat "$output_file"
        return
    fi

    if [[ $bats_exit -eq 0 ]]; then
        if [[ -n $BATS_SUMMARY ]]; then
            echo "$BATS_SUMMARY"
        else
            echo "Bats tests passed"
        fi
        return
    fi

    local in_failure=false
    while IFS= read -r line || [[ -n $line ]]; do
        case "$line" in
            not\ ok\ *)
                in_failure=true
                echo "$line"
                ;;
            ok\ *)
                in_failure=false
                ;;
            \#*)
                if [[ $in_failure == "true" ]]; then
                    echo "$line"
                fi
                ;;
        esac
    done < "$output_file"

    # Non-zero exit without any "not ok": surface runner errors/warnings hidden by the filter above.
    if [[ ${#BATS_FAILED_TESTS[@]} -eq 0 ]]; then
        echo "Bats output (non-TAP lines; no failing tests recorded):"
        grep -vE '^(ok |1\.\.|\s*$)' "$output_file" || true
    fi

    if [[ -n $BATS_SUMMARY ]]; then
        echo ""
        echo "$BATS_SUMMARY"
    fi
}

#######################################

#######################################
# print_summary_bats_results: Print bats failure details
#
# Description:
#   Print bats failures or incomplete run summary when bats did not pass.
#
# Globals:
#   BATS_FAILED_TESTS - Failing bats test entries
#   BATS_SUMMARY - Human-readable bats summary line
#   BATS_EXIT_CODE - Last bats exit code
#
# Arguments:
#   None
#
# Outputs:
#   Bats result details to stdout
#
# Returns:
#   None
#
# Usage:
#   print_summary_bats_results
#
#######################################
function print_summary_bats_results {
    if [[ ${#BATS_FAILED_TESTS[@]} -gt 0 ]]; then
        echo "❌ Bats test failures (${#BATS_FAILED_TESTS[@]}):"
        for test in "${BATS_FAILED_TESTS[@]}"; do
            echo "  - $test"
        done
        if [[ -n $BATS_SUMMARY ]]; then
            echo "  Summary: $BATS_SUMMARY"
        fi
        echo ""
    elif [[ ${BATS_EXIT_CODE:-0} -ne 0 ]]; then
        echo "❌ Bats tests did not complete successfully (exit ${BATS_EXIT_CODE})"
        if [[ -n $BATS_SUMMARY ]]; then
            echo "  Summary: $BATS_SUMMARY"
        else
            echo "  Summary: no TAP summary captured (run may have been interrupted)"
        fi
        echo ""
    fi
}

#######################################

#######################################
# print_summary_overall_result: Print warnings and final outcome
#
# Description:
#   Print scripts with warnings and the overall pass/fail message.
#
# Globals:
#   WARNING_SCRIPTS_LIST - List of warning scripts
#   FAILED_SCRIPTS - Failed scripts counter
#   BATS_FAILED_TESTS - Failing bats test entries
#   BATS_EXIT_CODE - Last bats exit code
#   WARNINGS_COUNT - Warnings counter
#
# Arguments:
#   None
#
# Outputs:
#   Final outcome to stdout
#
# Returns:
#   None
#
# Usage:
#   print_summary_overall_result
#
#######################################
function print_summary_overall_result {
    if [[ ${#WARNING_SCRIPTS_LIST[@]} -gt 0 ]]; then
        echo "⚠️  Scripts with warnings:"
        for script in "${WARNING_SCRIPTS_LIST[@]}"; do
            echo "  - $script"
        done
        echo ""
    fi

    if [[ $FAILED_SCRIPTS -eq 0 && ${#BATS_FAILED_TESTS[@]} -eq 0 && ${BATS_EXIT_CODE:-0} -eq 0 ]]; then
        if [[ $WARNINGS_COUNT -eq 0 ]]; then
            echo "🎉 All scripts passed validation with no warnings!"
        else
            echo "✅ All scripts passed validation (with $WARNINGS_COUNT warnings)"
        fi
        return
    fi

    local failure_parts=()
    if [[ $FAILED_SCRIPTS -gt 0 ]]; then
        failure_parts+=("$FAILED_SCRIPTS script(s)")
    fi
    if [[ ${#BATS_FAILED_TESTS[@]} -gt 0 ]]; then
        failure_parts+=("${#BATS_FAILED_TESTS[@]} bats test(s)")
    elif [[ ${BATS_EXIT_CODE:-0} -ne 0 ]]; then
        failure_parts+=("incomplete bats run (exit ${BATS_EXIT_CODE})")
    fi
    local joined=""
    if [[ ${#failure_parts[@]} -eq 2 ]]; then
        joined="${failure_parts[0]} and ${failure_parts[1]}"
    elif [[ ${#failure_parts[@]} -eq 1 ]]; then
        joined="${failure_parts[0]}"
    fi
    echo "❌ Validation failed: $joined"
}

#######################################

#######################################
# print_summary_script_lists: Print passed and failed script lists
#
# Description:
#   Print human-readable lists of scripts that passed or failed validation.
#
# Globals:
#   PASSED_SCRIPTS_LIST - List of passed scripts
#   FAILED_SCRIPTS_LIST - List of failed scripts
#
# Arguments:
#   None
#
# Outputs:
#   Script lists to stdout
#
# Returns:
#   None
#
# Usage:
#   print_summary_script_lists
#
#######################################
function print_summary_script_lists {
    if [[ ${#PASSED_SCRIPTS_LIST[@]} -gt 0 ]]; then
        echo "✅ Scripts that passed all validations:"
        for script in "${PASSED_SCRIPTS_LIST[@]}"; do
            echo "  - $script"
        done
        echo ""
    fi

    if [[ ${#FAILED_SCRIPTS_LIST[@]} -gt 0 ]]; then
        echo "❌ Scripts that failed validation:"
        for script in "${FAILED_SCRIPTS_LIST[@]}"; do
            echo "  - $script"
        done
        echo ""
    fi
}

#######################################

#######################################
# print_summary_statistics: Print validation counters
#
# Description:
#   Print total, passed, failed, bats, and warning counts for the run.
#
# Globals:
#   TOTAL_SCRIPTS - Total scripts counter
#   PASSED_SCRIPTS - Passed scripts counter
#   FAILED_SCRIPTS - Failed scripts counter
#   WARNINGS_COUNT - Warnings counter
#   BATS_FAILED_TESTS - Failing bats test entries
#   BATS_EXIT_CODE - Last bats exit code
#
# Arguments:
#   None
#
# Outputs:
#   Summary statistics to stdout
#
# Returns:
#   None
#
# Usage:
#   print_summary_statistics
#
#######################################
function print_summary_statistics {
    echo "📊 Statistics:"
    echo "  Total scripts validated: $TOTAL_SCRIPTS"
    echo "  Scripts passed: $PASSED_SCRIPTS"
    echo "  Scripts failed: $FAILED_SCRIPTS"
    if [[ ${#BATS_FAILED_TESTS[@]} -gt 0 ]]; then
        echo "  Bats test failures: ${#BATS_FAILED_TESTS[@]}"
    elif [[ ${BATS_EXIT_CODE:-0} -ne 0 ]]; then
        echo "  Bats exit code: ${BATS_EXIT_CODE}"
    fi
    echo "  Warnings issued: $WARNINGS_COUNT"
    echo ""
}

#######################################

#######################################
# record_script_validation_result: Update counters after validation
#
# Description:
#   Record pass/fail lists and warning entries from validation outcome flags.
#
# Globals:
#   PASSED_SCRIPTS - Passed scripts counter
#   FAILED_SCRIPTS - Failed scripts counter
#   PASSED_SCRIPTS_LIST - List of passed scripts
#   FAILED_SCRIPTS_LIST - List of failed scripts
#   WARNING_SCRIPTS_LIST - List of warning scripts
#
# Arguments:
#   $1 - Script path
#   $2 - Script basename
#   $3 - Relative path for reporting
#   $4 - validation_passed flag (true/false string)
#   $5 - shellcheck_passed flag (true/false string)
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   record_script_validation_result "$script" "$script_name" "$relative_path" true true
#
#######################################
function record_script_validation_result {
    local script="$1"
    local script_name="$2"
    local relative_path="$3"
    local validation_passed="$4"
    local shellcheck_passed="$5"

    if [[ $validation_passed == "true" ]]; then
        custom_log "INFO" "✅ All validations passed: $script_name"
        PASSED_SCRIPTS_LIST+=("$relative_path")
        PASSED_SCRIPTS=$((PASSED_SCRIPTS + 1))
    else
        if [[ $shellcheck_passed == "false" ]]; then
            custom_log "ERROR" "❌ Shellcheck failed: $script"
        fi
        FAILED_SCRIPTS_LIST+=("$relative_path")
        FAILED_SCRIPTS=$((FAILED_SCRIPTS + 1))
    fi
}

#######################################

#######################################
# resolve_user_search_path: Resolve a user search path under WORKSPACE_ROOT
#
# Description:
#   Normalize a user-provided relative or absolute search path.
#
# Globals:
#   WORKSPACE_ROOT - Workspace root directory
#
# Arguments:
#   $1 - User search path
#
# Outputs:
#   Absolute path to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   resolve_user_search_path "scripts/lib"
#
#######################################
function resolve_user_search_path {
    local search_path="$1"

    if [[ $search_path == /* ]]; then
        normalize_path "$search_path"
    else
        normalize_path "$WORKSPACE_ROOT/$search_path"
    fi
}

#######################################

#######################################
# run_bats_tests: Run bats test files given as arguments
#
# Description:
#   Run bats test files given as arguments
#
# Globals:
#   WORKSPACE_ROOT - Workspace root directory
#   BATS_JOBS - Optional parallel job count (default nproc; 1 = serial)
#
# Arguments:
#   $@ - List of test files
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   run_bats_tests "test1.bats" "test2.bats"
#
#######################################
function run_bats_tests {
    local tests=("$@")

    if [[ ${#tests[@]} -eq 0 ]]; then
        custom_log "DEBUG" "No bats tests found"
        return 0
    fi

    # Detect bats binary (bats or bats-core)
    local bats_bin=""
    if command -v bats &> /dev/null; then
        bats_bin="bats"
    elif command -v bats-core &> /dev/null; then
        bats_bin="bats-core"
    fi

    if [[ -z $bats_bin ]]; then
        custom_log "WARN" "Bats not found; skipping Bats tests"
        return 0
    fi

    custom_log "INFO" "Running Bats tests with: $bats_bin"

    # Run test files in parallel when a bats-supported runner (GNU parallel or rush) is installed.
    # BATS_JOBS overrides the job count; BATS_JOBS=1 forces serial execution.
    local -a bats_opts=(--formatter tap)
    local parallel_bin=""
    local jobs="${BATS_JOBS:-$(nproc 2> /dev/null || echo 1)}"
    if [[ $jobs -gt 1 ]]; then
        if command -v parallel &> /dev/null; then
            parallel_bin="parallel"
        elif command -v rush &> /dev/null; then
            parallel_bin="rush"
        fi
    fi
    if [[ -n $parallel_bin ]]; then
        # A mise shim re-resolves PATH and drops the bats libexec dir; launch the real binary instead.
        local runner_bin="$parallel_bin" runner_real=""
        if [[ $(command -v "$parallel_bin") == */shims/* ]] && command -v mise &> /dev/null; then
            runner_real=$(mise which "$parallel_bin" 2> /dev/null || true)
            if [[ -n $runner_real && -x $runner_real ]]; then
                runner_bin="$runner_real"
            fi
        fi
        bats_opts+=(--jobs "$jobs" --parallel-binary-name "$runner_bin" --no-parallelize-within-files)
        custom_log "INFO" "Bats parallel: jobs=$jobs runner=$parallel_bin"
    fi

    local bats_output
    bats_output=$(mktemp)
    local bats_exit=0

    # Full suite when --tests omitted; scoped --tests runs use the discovered file list.
    if [[ ${#TEST_PATHS[@]} -eq 0 && -d "$WORKSPACE_ROOT/test/bats" ]]; then
        pushd "$WORKSPACE_ROOT" > /dev/null || return 1
        if "$bats_bin" -r "test/bats" "${bats_opts[@]}" > "$bats_output" 2>&1; then
            bats_exit=0
        else
            bats_exit=$?
        fi
        popd > /dev/null || true
    elif "$bats_bin" "${tests[@]}" "${bats_opts[@]}" > "$bats_output" 2>&1; then
        bats_exit=0
    else
        bats_exit=$?
    fi

    print_bats_output "$bats_output" "$bats_exit"
    rm -f "$bats_output"

    BATS_EXIT_CODE=$bats_exit

    if [[ $bats_exit -eq 0 ]]; then
        custom_log "INFO" "Bats tests passed"
        return 0
    elif [[ ${#BATS_FAILED_TESTS[@]} -gt 0 ]]; then
        custom_log "ERROR" "Bats tests failed (${#BATS_FAILED_TESTS[@]} failure(s))"
        return 1
    else
        custom_log "ERROR" "Bats tests exited with status ${bats_exit} (no failing tests recorded; run may have been interrupted)"
        return 1
    fi
}

#######################################

#######################################
# run_script_validation_steps: Run per-script validation checks
#
# Description:
#   Execute shebang, permission, syntax, shellcheck, and doc checks.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Script path
#   $2 - Nameref to validation_passed flag (true/false string)
#   $3 - Nameref to shellcheck_passed flag (true/false string)
#
# Outputs:
#   None
#
# Returns:
#   0 on success
#
# Usage:
#   run_script_validation_steps "$script" validation_passed shellcheck_passed
#
#######################################
function run_script_validation_steps {
    local script="$1"
    local -n _validation_passed="$2"
    local -n _shellcheck_passed="$3"

    auto_fix_formatting "$script"

    if ! validate_shebang "$script"; then
        _validation_passed=false
    fi
    if ! validate_permissions "$script"; then
        _validation_passed=false
    fi
    if ! validate_syntax "$script"; then
        _validation_passed=false
    fi
    if ! run_shellcheck "$script"; then
        _shellcheck_passed=false
        _validation_passed=false
    fi

    if ! auto_fix_function_doc_order "$script"; then
        _validation_passed=false
    fi

    if ! validate_function_docs "$script"; then
        _validation_passed=false
    fi

    if ! validate_function_order "$script"; then
        _validation_passed=false
    fi

    analyze_functions "$script"
    check_complexity "$script"
}

#######################################

#######################################
# run_shellcheck: Function to run shellcheck
#
# Description:
#   Function to run shellcheck
#
# Globals:
#   VERBOSE - Enable verbose output
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   run_shellcheck "/path/to/script.sh"
#
#######################################
function run_shellcheck {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    custom_log "DEBUG" "Running shellcheck for: $script_name"

    local shellcheck_output
    if shellcheck_output=$(shellcheck -e SC1091 -f gcc "$script" 2>&1); then
        custom_log "DEBUG" "✅ Shellcheck passed: $script_name"
        return 0
    else
        custom_log "WARN" "⚠️  Shellcheck issues found: $script"
        if [[ $VERBOSE == "true" ]]; then
            echo "Shellcheck output:"
            # shellcheck disable=SC2001
            echo "$shellcheck_output" | sed 's/^/  /'
        else
            # shellcheck disable=SC2001
            echo "$shellcheck_output" | sed 's/^/  /' >&2
        fi
        return 1
    fi
}

#######################################

#######################################
# validate_function_docs: Opt-in Google-style function documentation checks
#
# Description:
#   When CHECK_FUNCTION_DOCS is true, verify each function has a preceding doc
#   block with Globals, Arguments, Outputs, and Returns (explicit None allowed).
#
# Globals:
#   CHECK_FUNCTION_DOCS - Enable function doc block section checks
#   VERBOSE - Enable verbose output
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   validate_function_docs "/path/to/script.sh"
#
#######################################
function validate_function_docs {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    if [[ $CHECK_FUNCTION_DOCS != "true" ]]; then
        return 0
    fi

    if [[ $script == *.bats ]]; then
        return 0
    fi

    custom_log "DEBUG" "Validating function doc blocks for: $script_name"

    local line_num func_sig doc_chunk issue
    local -a missing=()
    while IFS= read -r line_num; do
        [[ -z ${line_num} ]] && continue
        func_sig="$(sed -n "${line_num}p" "$script")"
        doc_chunk="$(extract_function_doc_block "$script" "$line_num")"

        if ! grep -qvE '^# (Globals|Arguments|Outputs|Returns):' < <(grep -E '^# .+' <<< "${doc_chunk}"); then
            missing+=("$(format_function_doc_issue "$script" "$line_num" "missing function description line")")
            continue
        fi

        while IFS= read -r issue; do
            [[ -z ${issue} ]] && continue
            missing+=("$(format_function_doc_issue "$script" "$line_num" "$issue")")
        done < <(function_doc_section_issues "${doc_chunk}" "${func_sig}")
    done < <(grep -nE '^function [a-zA-Z_][a-zA-Z0-9_]*(\(\))? \{' "$script" 2> /dev/null | cut -d: -f1 || true)

    if [[ ${#missing[@]} -gt 0 ]]; then
        custom_log "ERROR" "❌ Function doc block validation failed: $script_name"
        printf '%s\n' "${missing[@]}" >&2
        return 1
    fi

    custom_log "DEBUG" "✅ Function doc block validation passed: $script_name"
    return 0
}

#######################################
# validate_function_order: Opt-in function order check (G-03)
#
# Description:
#   When CHECK_FUNCTION_DOCS is true, verifies top-level functions appear in the order
#   show_usage, parse_arguments, other functions in a-z order, then main. Scripts without
#   show_usage/parse_arguments/main (sourced libraries) are checked for a-z order only.
#   Heredoc bodies are skipped so text such as "terraform {" is never read as a function.
#   Detection only: nothing is rewritten.
#
# Globals:
#   CHECK_FUNCTION_DOCS - Enable function doc and order checks
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   Writes the first out-of-order function to stderr on failure
#
# Returns:
#   0 when in order or the check is disabled; 1 when out of order
#
# Usage:
#   validate_function_order "/path/to/script.sh"
#
#######################################
function validate_function_order {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    if [[ $CHECK_FUNCTION_DOCS != "true" ]]; then
        return 0
    fi

    if [[ $script == *.bats ]]; then
        return 0
    fi

    custom_log "DEBUG" "Validating function order for: $script_name"

    local -a names=()
    local -a lines=()
    local entry
    while IFS= read -r entry; do
        [[ -z ${entry} ]] && continue
        lines+=("${entry%%:*}")
        names+=("${entry#*:}")
    done < <(awk '
        heredoc != "" {
            line = $0
            sub(/^[ \t]+/, "", line)
            if (line == heredoc) { heredoc = "" }
            next
        }
        /^(function[ \t]+)?[A-Za-z_][A-Za-z0-9_]*[ \t]*(\(\))?[ \t]*\{[ \t]*$/ {
            name = $0
            sub(/^function[ \t]+/, "", name)
            sub(/[ \t]*(\(\))?[ \t]*\{[ \t]*$/, "", name)
            print NR ":" name
            next
        }
        # "(^|[^<])<<" so a here-string ("<<<") is not mistaken for a heredoc
        match($0, /(^|[^<])<<-?[ \t]*["\x27]?[A-Za-z_][A-Za-z0-9_]*["\x27]?/) {
            tag = substr($0, RSTART, RLENGTH)
            sub(/^[^<]?<<-?[ \t]*["\x27]?/, "", tag)
            sub(/["\x27]$/, "", tag)
            heredoc = tag
        }
    ' "$script" 2> /dev/null || true)

    if [[ ${#names[@]} -lt 2 ]]; then
        return 0
    fi

    local -a middle=()
    local -a expected=()
    local name has_main=false
    for name in "${names[@]}"; do
        case "$name" in
            show_usage | parse_arguments) ;;
            main) has_main=true ;;
            *) middle+=("$name") ;;
        esac
    done

    # Expected: show_usage, parse_arguments (when present), a-z (byte order), main (when present)
    local item
    for item in show_usage parse_arguments; do
        for name in "${names[@]}"; do
            [[ $name == "$item" ]] && expected+=("$item")
        done
    done
    if [[ ${#middle[@]} -gt 0 ]]; then
        while IFS= read -r item; do
            expected+=("$item")
        done < <(printf '%s\n' "${middle[@]}" | LC_ALL=C sort)
    fi
    [[ $has_main == "true" ]] && expected+=("main")

    local i
    for ((i = 0; i < ${#names[@]}; i++)); do
        if [[ ${names[i]} != "${expected[i]}" ]]; then
            custom_log "ERROR" "❌ Function order validation failed: $script_name"
            echo "$script:${lines[i]}: function '${names[i]}' is out of order (expected '${expected[i]}' here; G-03: show_usage, parse_arguments, a-z, main)" >&2
            return 1
        fi
    done

    custom_log "DEBUG" "✅ Function order validation passed: $script_name"
    return 0
}

#######################################
# validate_permissions: Function to validate file permissions
#
# Description:
#   Function to validate file permissions
#
# Globals:
#   AUTO_FIX - Enable auto-fix mode
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   validate_permissions "/path/to/script.sh"
#
#######################################
function validate_permissions {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    custom_log "DEBUG" "Validating permissions for: $script_name"

    if [[ $script == *.bats ]]; then
        custom_log "DEBUG" "Skipping executable check for Bats file: $script_name"
        return 0
    fi

    if [[ -x $script ]]; then
        custom_log "DEBUG" "✅ Script is executable: $script_name"
        return 0
    else
        custom_log "WARN" "⚠️  Script is not executable: $script_name"
        if [[ $AUTO_FIX == "true" ]]; then
            custom_log "INFO" "Auto-fixing permissions for: $script_name"
            if chmod +x "$script"; then
                custom_log "INFO" "✅ Made executable: $script_name"
                # Fixed: the run must not be reported as failed because of an issue it just repaired
                return 0
            fi
            custom_log "ERROR" "Failed to make executable: $script_name"
        fi
        return 1
    fi
}

#######################################

#######################################
# validate_script: Function to validate a single script
#
# Description:
#   Orchestrate accessibility checks, validation steps, and result recording.
#
# Globals:
#   WORKSPACE_ROOT - Workspace root directory
#   TOTAL_SCRIPTS - Total scripts counter
#   PASSED_SCRIPTS - Passed scripts counter
#   FAILED_SCRIPTS - Failed scripts counter
#   PASSED_SCRIPTS_LIST - List of passed scripts
#   FAILED_SCRIPTS_LIST - List of failed scripts
#   WARNING_SCRIPTS_LIST - List of warning scripts
#   VERBOSE - Enable verbose output
#   AUTO_FIX - Enable auto-fix mode
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   validate_script "/path/to/script.sh"
#
#######################################
function validate_script {
    local script
    script="$(normalize_path "$1")"
    local script_name
    script_name="$(basename "$script")"
    local relative_path
    # shellcheck disable=SC2295
    relative_path="${script#$WORKSPACE_ROOT/}"
    local validation_passed=true
    local shellcheck_passed=true

    TOTAL_SCRIPTS=$((TOTAL_SCRIPTS + 1))
    custom_log "INFO" "Validating script: $relative_path"

    if ! validate_script_accessible "$script" "$script_name" "$relative_path"; then
        return 1
    fi

    run_script_validation_steps "$script" validation_passed shellcheck_passed

    record_script_validation_result "$script" "$script_name" "$relative_path" "$validation_passed" "$shellcheck_passed"
}

#######################################

#######################################
# validate_script_accessible: Verify script path is readable
#
# Description:
#   Skip directories and ensure the target path exists and is readable.
#
# Globals:
#   TOTAL_SCRIPTS - Total scripts counter
#   FAILED_SCRIPTS - Failed scripts counter
#   FAILED_SCRIPTS_LIST - List of failed scripts
#
# Arguments:
#   $1 - Script path
#   $2 - Script basename
#   $3 - Relative path for reporting
#
# Outputs:
#   None
#
# Returns:
#   0 when accessible, 1 otherwise
#
# Usage:
#   validate_script_accessible "$script" "$script_name" "$relative_path"
#
#######################################
function validate_script_accessible {
    local script="$1"
    local script_name="$2"
    local relative_path="$3"

    if [[ -d $script ]]; then
        custom_log "DEBUG" "Skipping directory: $script_name"
        TOTAL_SCRIPTS=$((TOTAL_SCRIPTS - 1))
        return 1
    fi

    if [[ -f $script ]] && [[ -r $script ]]; then
        return 0
    fi

    custom_log "ERROR" "❌ Script not accessible: $script_name"
    FAILED_SCRIPTS_LIST+=("$relative_path (not accessible)")
    FAILED_SCRIPTS=$((FAILED_SCRIPTS + 1))
    return 1
}

#######################################

#######################################
# validate_shebang: Function to validate shebang
#
# Description:
#   Function to validate shebang
#
# Globals:
#   AUTO_FIX - Enable auto-fix mode
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   validate_shebang "/path/to/script.sh"
#
#######################################
function validate_shebang {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    custom_log "DEBUG" "Validating shebang for: $script_name"

    local first_line
    first_line=$(head -1 "$script" 2> /dev/null)

    if [[ $first_line =~ ^#!/.*sh ]] || [[ $first_line =~ ^#!/.*bats ]]; then
        custom_log "DEBUG" "✅ Valid shebang: $script_name ($first_line)"
        return 0
    elif [[ $first_line =~ ^#! ]]; then
        custom_log "WARN" "⚠️  Non-shell shebang: $script_name ($first_line)"
        return 1
    else
        custom_log "WARN" "⚠️  Missing or invalid shebang: $script_name"
        if [[ $AUTO_FIX == "true" ]]; then
            custom_log "INFO" "Auto-fixing shebang for: $script_name"
            # Create backup and add shebang with error handling
            if ! cp "$script" "$script.bak"; then
                custom_log "ERROR" "Failed to create backup: $script_name"
                return 1
            fi
            if ! echo "#!/bin/bash" > "$script.tmp"; then
                custom_log "ERROR" "Failed to write temp file: $script_name"
                rm -f "$script.bak"
                return 1
            fi
            if ! cat "$script.bak" >> "$script.tmp"; then
                custom_log "ERROR" "Failed to append content: $script_name"
                rm -f "$script.bak" "$script.tmp"
                return 1
            fi
            # The new file is created under umask 027; keep the original mode (e.g. the exec bit)
            if ! chmod --reference="$script" "$script.tmp" 2> /dev/null && ! chmod "$(stat -f '%Lp' "$script" 2> /dev/null)" "$script.tmp" 2> /dev/null; then
                custom_log "WARN" "Could not preserve file mode: $script_name"
            fi
            if ! mv "$script.tmp" "$script"; then
                custom_log "ERROR" "Failed to replace original file: $script_name"
                rm -f "$script.tmp"
                # Restore from backup
                mv "$script.bak" "$script" 2> /dev/null
                return 1
            fi
            rm -f "$script.bak"
            custom_log "INFO" "✅ Added shebang to: $script_name"
            return 0
        fi
        return 1
    fi
}

#######################################

#######################################
# validate_syntax: Function to validate script syntax
#
# Description:
#   Function to validate script syntax
#
# Globals:
#   VERBOSE - Enable verbose output
#
# Arguments:
#   $1 - Script path
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
#
# Usage:
#   validate_syntax "/path/to/script.sh"
#
#######################################
function validate_syntax {
    local script="$1"
    local script_name
    script_name="$(basename "$script")"

    custom_log "DEBUG" "Validating syntax for: $script_name"

    if [[ $script == *.bats ]]; then
        custom_log "DEBUG" "Skipping bash syntax validation for Bats file: $script_name"
        return 0
    fi

    if bash -n "$script" 2> /dev/null; then
        custom_log "DEBUG" "✅ Syntax validation passed: $script_name"
        return 0
    else
        local error_output
        error_output=$(bash -n "$script" 2>&1)
        custom_log "ERROR" "❌ Syntax validation failed: $script_name"
        if [[ $VERBOSE == "true" ]]; then
            echo "Syntax errors:"
            # shellcheck disable=SC2001
            echo "$error_output" | sed 's/^/  /'
        fi
        return 1
    fi
}

#######################################

#######################################
# main: Main process
#
# Description:
#   Orchestrate script discovery, validation, Bats execution, and reporting.
#
# Globals:
#   WORKSPACE_ROOT - Workspace root directory
#   SEARCH_PATHS - Script discovery paths
#   TEST_PATHS - Bats discovery paths from --tests
#   IS_SCOPED - User provided script paths
#   SKIP_SCRIPTS - Skip shell-script validation
#   SKIP_TESTS - Skip Bats execution
#   AUTO_FIX - Enable auto-fix mode
#   VERBOSE - Enable verbose output
#   QUIET - Suppress non-error output
#   FAILED_SCRIPTS - Counter for failed scripts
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
    # Parse arguments
    parse_arguments "$@"

    if [[ ${#SEARCH_PATHS[@]} -eq 0 && $SKIP_SCRIPTS != "true" ]]; then
        SEARCH_PATHS=("$WORKSPACE_ROOT")
    elif [[ ${#SEARCH_PATHS[@]} -gt 0 ]]; then
        IS_SCOPED=true
    fi

    require_dependencies "bash" "find" "grep" "sed" "shellcheck" "shfmt"

    if [[ $SKIP_TESTS != "true" ]]; then
        if ! command -v bats &> /dev/null && ! command -v bats-core &> /dev/null; then
            error_exit "Missing required test runner: install 'bats' or 'bats-core' to run tests"
        fi
    fi

    custom_echo_section "Comprehensive Script Validation Tool"
    custom_log "INFO" "Workspace root: $WORKSPACE_ROOT"
    custom_log "INFO" "Auto-fix mode: $AUTO_FIX"
    custom_log "INFO" "Verbose mode: $VERBOSE"
    custom_log "INFO" "Quiet mode: $QUIET"
    custom_log "INFO" "Function doc checks: $CHECK_FUNCTION_DOCS"
    custom_log "INFO" "Scoped mode: $IS_SCOPED"
    custom_log "INFO" "Skip scripts: $SKIP_SCRIPTS"
    custom_log "INFO" "Skip tests: $SKIP_TESTS"
    if [[ $IS_SCOPED == "true" ]]; then
        custom_log "INFO" "Script paths: ${SEARCH_PATHS[*]}"
    fi
    if [[ ${#TEST_PATHS[@]} -gt 0 ]]; then
        custom_log "INFO" "Test paths: ${TEST_PATHS[*]}"
    fi

    local scripts=()
    if [[ $SKIP_SCRIPTS != "true" ]]; then
        custom_echo_section "Script Discovery"
        readarray -t scripts < <(find_shell_scripts)

        if [[ ${#scripts[@]} -eq 0 ]]; then
            custom_log "WARN" "No shell scripts found in the workspace"
            if [[ $SKIP_TESTS == "true" || ${#TEST_PATHS[@]} -gt 0 ]]; then
                :
            else
                exit 0
            fi
        else
            custom_log "INFO" "Found ${#scripts[@]} shell scripts to validate"
            custom_echo_section "Script Validation"
            for script in "${scripts[@]}"; do
                # Failures are recorded in FAILED_SCRIPTS; do not let set -e skip the summary and tests
                validate_script "$script" || true
            done
        fi
    fi

    if [[ $SKIP_TESTS != "true" ]]; then
        custom_echo_section "Tests"
        mapfile -t bats_files < <(find_bats_tests)
        if [[ ${#bats_files[@]} -gt 0 ]]; then
            run_bats_tests "${bats_files[@]}" || true
        else
            custom_log "INFO" "No bats tests found to run"
        fi
    fi

    # Generate summary report (after running tests so failures are included)
    generate_summary_report

    # Generate recommendations
    generate_recommendations

    custom_echo_section "Validation Complete"

    local scripts_status="PASS" bats_status="PASS" scripts_detail="" bats_detail=""
    if [[ $SKIP_SCRIPTS == "true" ]]; then
        scripts_status="SKIP"
    elif [[ $FAILED_SCRIPTS -gt 0 ]]; then
        scripts_status="FAIL"
        scripts_detail="|${FAILED_SCRIPTS} failed"
    elif [[ ${WARNINGS_COUNT:-0} -gt 0 ]]; then
        scripts_status="WARN"
        scripts_detail="|${WARNINGS_COUNT} warnings"
    fi
    if [[ $SKIP_TESTS == "true" ]]; then
        bats_status="SKIP"
    elif [[ ${#BATS_FAILED_TESTS[@]} -gt 0 ]]; then
        bats_status="FAIL"
        bats_detail="|${#BATS_FAILED_TESTS[@]} failed"
    elif [[ ${BATS_EXIT_CODE:-0} -ne 0 ]]; then
        bats_status="FAIL"
        bats_detail="|incomplete run (exit ${BATS_EXIT_CODE})"
    fi
    print_validation_result shell-script "$SECONDS" \
        "scripts=${scripts_status}${scripts_detail}" \
        "bats=${bats_status}${bats_detail}" || true

    # Exit with appropriate code
    if [[ $FAILED_SCRIPTS -gt 0 ]] || [[ ${#BATS_FAILED_TESTS[@]} -gt 0 ]] || [[ ${BATS_EXIT_CODE:-0} -ne 0 ]]; then
        exit 1
    fi
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
