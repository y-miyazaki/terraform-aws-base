#!/bin/bash
#######################################
# Description: Update the version written in a Go repository and release it
#
# Usage: ./release.sh [options] [version]
#   options:
#     -h, --help   Display this help message
#     --dry-run    Show the versions and files without changing anything
#   version        vX.Y.Z (default: latest tag with the patch number raised by one)
#
# Output:
# - A release commit pushed to the default branch and a started release workflow
#
# Design Rules:
# - Replaces the latest tag's version in Markdown files and Go sources only
#   (go.mod, CHANGELOG.md and workflows keep their own versions)
# - The release workflow creates the tag, so the tag includes the version update
#
# Dependencies:
# - git, gh (authenticated)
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
BRANCH=""
DRY_RUN=false
VERSION=""
WORKFLOW="on-cd-go-releaser.yaml"

#######################################
# show_usage: Display script usage information
#
# Arguments:
#   $1 - Exit status (default: 0)
#
# Outputs:
#   Writes to stdout
#
# Returns:
#   Exits with the given status
#
#######################################
function show_usage {
    cat << USAGE
Usage: $(basename "$0") [options] [version]

Description: Update the version written in the repository of the current
directory, push it to the default branch and start ${WORKFLOW}

Options:
  -h, --help   Display this help message
  --dry-run    Show the versions and files without changing anything

Arguments:
  version      vX.Y.Z (default: latest tag with the patch number raised by one)
USAGE
    exit "${1:-0}"
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   DRY_RUN - Set by --dry-run
#   VERSION - Set to the requested version
#
# Arguments:
#   $@ - Command line arguments
#
# Returns:
#   Exits with non-zero status on an unknown option or a second version
#
#######################################
function parse_arguments {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h | --help) show_usage ;;
            --dry-run) DRY_RUN=true ;;
            -*) error_exit "Unknown option: $1" ;;
            *)
                [[ -z $VERSION ]] || error_exit "Unexpected argument: $1"
                VERSION="$1"
                ;;
        esac
        shift
    done
}

#######################################
# check_repository: Require a clean, up to date default branch
#
# Globals:
#   BRANCH   - Set to the default branch
#   WORKFLOW - Release workflow file name
#
# Returns:
#   Exits with non-zero status when the repository cannot be released
#
#######################################
function check_repository {
    [[ -f .github/workflows/${WORKFLOW} ]] || error_exit "No .github/workflows/${WORKFLOW} in this repository"
    [[ -z $(git status --porcelain) ]] || error_exit "The working tree has uncommitted changes"
    git fetch --quiet --tags origin
    BRANCH=$(git ls-remote --symref origin HEAD | sed -n 's#^ref: refs/heads/\(.*\)[[:space:]]HEAD$#\1#p')
    [[ -n $BRANCH ]] || error_exit "Cannot read the default branch of origin"
    [[ $(git branch --show-current) == "$BRANCH" ]] || error_exit "Check out ${BRANCH} first"
    [[ $(git rev-parse HEAD) == "$(git rev-parse "origin/${BRANCH}")" ]] \
        || error_exit "${BRANCH} differs from origin/${BRANCH}"
}

#######################################
# main: Main process
#
# Arguments:
#   $@ - Command line arguments
#
# Returns:
#   0 on success, non-zero on failure
#
#######################################
function main {
    parse_arguments "$@"
    require_dependencies "git" "gh"

    cd "$(git rev-parse --show-toplevel)"
    check_repository

    local current
    current=$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed -n 1p || true)
    [[ -n $current ]] || error_exit "No vX.Y.Z tag to start from"
    [[ -n $VERSION ]] || VERSION="${current%.*}.$((${current##*.} + 1))"
    [[ $VERSION =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || error_exit "Version must be vX.Y.Z: ${VERSION}"
    ! git rev-parse -q --verify "refs/tags/${VERSION}" > /dev/null || error_exit "Tag already exists: ${VERSION}"

    # The version followed and preceded by something that is not part of a longer number
    local pattern="(^|[^0-9A-Za-z.])${current//./\\.}([^0-9.-]|\\.[^0-9]|\\.?$)"
    local files=() file
    while IFS= read -r file; do
        files+=("$file")
    done < <(git grep -lE "$pattern" -- '*.md' '*.go' ':!*CHANGELOG.md' || true)

    echo "Release: ${current} -> ${VERSION}"
    [[ ${#files[@]} -eq 0 ]] || printf '  %s\n' "${files[@]}"
    if [[ $DRY_RUN == "true" ]]; then
        return 0
    fi

    if [[ ${#files[@]} -gt 0 ]]; then
        for file in "${files[@]}"; do
            # Twice: two versions separated by one character share that character
            sed -E -e "s#${pattern}#\\1${VERSION}\\2#g" -e "s#${pattern}#\\1${VERSION}\\2#g" "$file" > "${file}.release"
            cat "${file}.release" > "$file"
            rm -f "${file}.release"
        done
        git add -- "${files[@]}"
        git commit -q -m "chore(release): ${VERSION}"
        git push -q origin "$BRANCH"
    fi

    gh api -X POST "repos/{owner}/{repo}/actions/workflows/${WORKFLOW}/dispatches" \
        -f "ref=${BRANCH}" -f "inputs[version]=${VERSION}"
    log "INFO" "Started ${WORKFLOW} for ${VERSION}"
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
