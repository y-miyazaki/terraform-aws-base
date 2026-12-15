#!/bin/bash
#######################################
# Description: Markdown validation for files and directories (syntax and links)
#
# Usage: ./validate.sh [options] [path ...]
#   options:
#     -h, --help       Display this help message
#     -v, --verbose    Show markdownlint-cli2 output
#     -q, --quiet      Suppress non-error output
#     -f, --fix        Apply markdownlint-cli2 fixes in place (read-only by default)
#         --changed-only Validate only Markdown files with uncommitted git changes
#   arguments:
#     path             Markdown files or directories; shell-expanded globs allowed
#                      Default: .
#
# Output:
# - Human-readable validation results (terminal output)
# - JSON format output for machine parsing
#
# Design Rules:
# - Validate markdown syntax with markdownlint-cli2
# - Validate markdown links with markdown-link-check
# - Exit with non-zero status when any check fails
#
# Dependencies:
# - bash (POSIX bash, /bin/bash)
# - find (standard Unix utility)
# - node (Node.js runtime for CLI tools)
# - npm (Node.js package manager)
# - markdownlint-cli2 (Node.js CLI, installed via npm)
# - markdown-link-check (Node.js CLI, installed via npm)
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

CHANGED_ONLY=false
FIX=false
QUIET=false
VERBOSE=false
declare -a target_paths=()
declare -a check_names=()
declare -a check_statuses=()
declare -a check_details=()
declare -a markdown_files=()

#######################################
# cleanup: Cleanup hook
#
# Description:
#   No-op cleanup placeholder to keep trap behavior consistent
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
# Usage:
#   cleanup
#
#######################################
function cleanup {
    true
}

#######################################
# say: Print a non-error status line unless --quiet
#
# Description:
#   Wraps echo for PASS and SKIP messages so --quiet suppresses them
#
# Globals:
#   QUIET - Suppress output when true
#
# Arguments:
#   $* - Message
#
# Outputs:
#   Message to stdout unless QUIET=true
#
# Returns:
#   None
#
#######################################
function say {
    if [[ ${QUIET} != true ]]; then
        echo "$*"
    fi
}

#######################################
# show_usage: Display script usage information
#
# Description:
#   Prints usage, options, and examples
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
Usage: validate.sh [options] [path ...]

Description:
    Deterministic Markdown validation for files and directories.

Options:
    -h, --help       Display this help message
    -v, --verbose    Show markdownlint-cli2 output
    -q, --quiet      Suppress non-error output
    -f, --fix        Apply markdownlint-cli2 fixes in place (read-only by default)
        --changed-only  Validate only Markdown files with uncommitted git changes
                        (staged, unstaged, untracked); paths narrow the set

Arguments:
    path        Markdown files or directories (shell-expanded globs allowed)
                Default: . (current directory)

Validation Checks:
    - Markdown syntax (markdownlint-cli2)
    - Markdown links (markdown-link-check)

Examples:
  ./validate.sh
    ./validate.sh ./README.md ./docs/
    ./validate.sh --changed-only --fix
EOF
    exit 0
}

#######################################
# parse_arguments: Parse and validate command line arguments
#
# Description:
#   Parses options and path arguments; validates and normalizes every path
#
# Globals:
#   CHANGED_ONLY, FIX, QUIET, VERBOSE - Option flags
#   target_paths - Normalized target paths (default ".")
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   None
#
# Returns:
#   Exits with error when input is invalid
#
# Usage:
#   parse_arguments "$@"
#
#######################################
function parse_arguments {
    local path
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h | --help)
                show_usage
                ;;
            -v | --verbose)
                VERBOSE=true
                ;;
            -q | --quiet)
                QUIET=true
                ;;
            -f | --fix)
                FIX=true
                ;;
            --changed-only)
                CHANGED_ONLY=true
                ;;
            -*)
                error_exit "Error: Unknown option: $1. Use -h for help."
                ;;
            *)
                target_paths+=("$1")
                ;;
        esac
        shift
    done

    if [[ ${#target_paths[@]} -eq 0 ]]; then
        target_paths=(".")
    fi

    for path in "${!target_paths[@]}"; do
        if [[ ! -e ${target_paths[${path}]} ]]; then
            error_exit "Error: Path not found: ${target_paths[${path}]}"
        fi
        target_paths[path]="$(realpath "${target_paths[${path}]}")"
    done
}

#######################################
# collect_markdown_files: Resolve markdown files from target input
#
# Description:
#   Populates markdown_files from target_paths (files or directories);
#   with --changed-only, only files with uncommitted git changes under those paths
#
# Globals:
#   CHANGED_ONLY - Restrict to uncommitted git changes
#   target_paths - Source paths to scan
#   markdown_files - Resolved markdown file list
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with error when a file target is not .md
#
# Usage:
#   collect_markdown_files
#
#######################################
function collect_markdown_files {
    local path
    local changed
    markdown_files=()

    if [[ ${CHANGED_ONLY} == true ]]; then
        git rev-parse --is-inside-work-tree > /dev/null 2>&1 || error_exit "Error: --changed-only requires a git work tree"
        local root
        root="$(git rev-parse --show-toplevel)"
        while IFS= read -r changed; do
            [[ -n ${changed} ]] || continue
            for path in "${target_paths[@]}"; do
                if [[ ${root}/${changed} == "${path}" || ${root}/${changed} == "${path}"/* ]]; then
                    markdown_files+=("${root}/${changed}")
                    break
                fi
            done
        done < <(
            {
                git -C "${root}" diff --name-only --diff-filter=d HEAD -- '*.md' 2> /dev/null || git -C "${root}" diff --name-only --diff-filter=d -- '*.md'
                git -C "${root}" ls-files --others --exclude-standard -- '*.md'
            } | sort -u
        )
        return
    fi

    for path in "${target_paths[@]}"; do
        if [[ -f ${path} ]]; then
            if [[ ${path} != *.md ]]; then
                error_exit "Error: File must have .md extension: ${path}"
            fi
            markdown_files+=("${path}")
        else
            mapfile -t -O "${#markdown_files[@]}" markdown_files < <(find "${path}" -type f -name "*.md" ! -path "*/node_modules/*" ! -path "*/.git/*" | sort)
        fi
    done
    mapfile -t markdown_files < <(printf '%s\n' "${markdown_files[@]}" | sort -u | sed '/^$/d')
}

#######################################
# print_json_results: Print machine-readable JSON output
#
# Description:
#   Prints validation results in JSON format
#
# Arguments:
#   $1 - Overall status (PASS/FAIL)
#
# Globals:
#   None
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   print_json_results "PASS"
#
#######################################

#######################################
# validate_markdown_files: Validate Markdown files with markdownlint-cli2 and markdown-link-check
#
# Description:
#   Runs markdownlint-cli2 on workspace Markdown files and optionally checks links
#   Skips if tools are not installed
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
#   None (stores check result)
#
# Usage:
#   validate_markdown_files
#
#######################################
function validate_markdown_files {
    collect_markdown_files

    if ! command -v markdownlint-cli2 > /dev/null 2>&1; then
        check_names+=("Markdown Syntax")
        check_statuses+=("SKIP")
        check_details+=("markdownlint-cli2 not installed")
        say "⊘ Markdown syntax validation skipped (markdownlint-cli2 not found)"
    else
        if [[ ${#markdown_files[@]} -eq 0 ]]; then
            check_names+=("Markdown Syntax")
            check_statuses+=("SKIP")
            check_details+=("no Markdown files found")
            say "⊘ Markdown syntax validation skipped (no .md files found)"
        else
            local lint_output=""
            if [[ ${FIX} == true ]]; then
                # Rewrite fixable issues first; the status comes from the plain run below
                markdownlint-cli2 --fix "${markdown_files[@]}" > /dev/null 2>&1 || true
            fi
            if lint_output="$(markdownlint-cli2 "${markdown_files[@]}" 2>&1)"; then
                if [[ ${VERBOSE} == true ]]; then
                    echo "${lint_output}"
                fi
                check_names+=("Markdown Syntax")
                check_statuses+=("PASS")
                check_details+=("${#markdown_files[@]} files")
                say "✓ Markdown files pass markdownlint-cli2"
            else
                check_names+=("Markdown Syntax")
                check_statuses+=("FAIL")
                check_details+=("markdownlint-cli2 validation failed")
                if [[ ${VERBOSE} == true ]]; then
                    echo "${lint_output}"
                fi
                echo "✗ Markdown files fail markdownlint-cli2 validation"
            fi
        fi
    fi

    if ! command -v markdown-link-check > /dev/null 2>&1; then
        check_names+=("Markdown Links")
        check_statuses+=("SKIP")
        check_details+=("markdown-link-check not installed")
        say "⊘ Markdown link validation skipped (markdown-link-check not found)"
    else
        if [[ ${#markdown_files[@]} -eq 0 ]]; then
            check_names+=("Markdown Links")
            check_statuses+=("SKIP")
            check_details+=("no Markdown files found")
            say "⊘ Markdown link validation skipped (no .md files found)"
        else
            local -a mlc_config_args=()
            if [[ -f .markdown-link-check.json ]]; then
                mlc_config_args=(-c .markdown-link-check.json)
            fi

            local file
            local link_failed=false
            local failing_file=""
            local failing_output=""
            for file in "${markdown_files[@]}"; do
                if ! failing_output="$(markdown-link-check "${mlc_config_args[@]}" "${file}" 2>&1)"; then
                    link_failed=true
                    failing_file="${file}"
                    echo "${failing_output}"
                    break
                fi
            done

            if [[ ${link_failed} == true ]]; then
                check_names+=("Markdown Links")
                check_statuses+=("FAIL")
                if [[ -n ${failing_output} ]]; then
                    failing_output="${failing_output//$'\n'/ }"
                    check_details+=("markdown-link-check failed for ${failing_file}: ${failing_output}")
                else
                    check_details+=("markdown-link-check validation failed for ${failing_file}")
                fi
                echo "✗ Some Markdown links are broken"
            else
                check_names+=("Markdown Links")
                check_statuses+=("PASS")
                check_details+=("${#markdown_files[@]} files")
                say "✓ Markdown links are valid"
            fi
        fi
    fi
}
#######################################
# print_json_results: Function implementation
#
# Globals:
#   check_names - Parallel validation result names
#   check_statuses - Parallel validation statuses
#   check_details - Parallel validation details
#
# Arguments:
#   $1 - Overall status string
#
# Outputs:
#   JSON validation summary to stdout
#
# Returns:
#   None
#
#######################################

function print_json_results {
    local overall_status="$1"
    local i

    echo
    echo "#--------------------------------------------------------------"
    echo "# JSON Output"
    echo "#--------------------------------------------------------------"
    echo "{"
    echo '  "validation_results": ['

    for i in "${!check_names[@]}"; do
        local comma=""
        if [[ ${i} -lt $((${#check_names[@]} - 1)) ]]; then
            comma=","
        fi

        printf '    {"check": "%s", "status": "%s", "detail": "%s"}%s\n' \
            "${check_names[${i}]//\"/\\\"}" \
            "${check_statuses[${i}]//\"/\\\"}" \
            "${check_details[${i}]//\"/\\\"}" \
            "${comma}"
    done

    echo "  ],"
    echo "  \"overall_status\": \"${overall_status}\""
    echo "}"
}

#######################################
# main: Run validation checks
#
# Description:
#   Parses arguments, executes all checks, prints summary and JSON output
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
#   0 when all checks pass, 1 otherwise
#
# Usage:
#   main "$@"
#
#######################################
function main {
    trap cleanup EXIT

    parse_arguments "$@"

    validate_markdown_files

    local overall_status="PASS"
    local status
    for status in "${check_statuses[@]}"; do
        if [[ ${status} == "FAIL" ]]; then
            overall_status="FAIL"
            break
        fi
    done

    if [[ ${QUIET} != true || ${overall_status} == "FAIL" ]]; then
        print_json_results "${overall_status}"
    fi

    if [[ ${overall_status} == "FAIL" ]]; then
        exit 1
    fi

    exit 0
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
