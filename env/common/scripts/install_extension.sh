#!/bin/bash
#######################################
# Description:
#   Install the extensions of external CLIs when they are missing (currently gh extensions).
#   - github/gh-aw (pinned to GH_AW_VERSION)
#   - github/gh-actions-lock (workflow dependency lockfiles, pinned to GH_ACTIONS_LOCK_VERSION)
#
# Usage:
#   mise run install-extension
#   bash env/common/scripts/install_extension.sh [-h|--help]
#
# Design Rules:
#   - Run through the mise task install-extension. mise cannot install these: gh only runs
#     extensions placed in its own extension directory.
#   - Best effort and idempotent: an installed extension is skipped, a failed install warns on
#     stderr, and the exit status stays 0.
#   - The pins live here only; update GH_AW_VERSION and GH_ACTIONS_LOCK_VERSION when bumping an extension.
#   - A missing gh is not an error (nothing to install into).
#
# Output:
#   "[warn] ..." lines on stderr for failed installs.
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

# Global variables
GH_ACTIONS_LOCK_VERSION="${GH_ACTIONS_LOCK_VERSION:-v0.5.1}"
GH_AW_VERSION="${GH_AW_VERSION:-v1.5.0}"

#######################################
# show_usage: Print usage and exit
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Usage on stdout
#
# Returns:
#   Exits 0
#######################################
function show_usage {
    cat << 'EOF'
Usage: install_extension.sh [-h|--help]

Options:
  -h, --help  Show this help and exit

Install the gh extensions gh-aw and gh-actions-lock when they are missing.

Environment:
  GH_ACTIONS_LOCK_VERSION  gh-actions-lock release tag to install (default v0.5.1)
  GH_AW_VERSION            gh-aw release tag to install (default v1.5.0)

Examples:
  mise run install-extension
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   None
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   Usage on -h/--help; error on stderr for an unknown argument
#
# Returns:
#   0 on success; exits 1 for an unknown argument
#######################################
function parse_arguments {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                show_usage
                ;;
            *)
                echo "ERROR: Unknown argument: $1" >&2
                exit 1
                ;;
        esac
    done
}

#######################################
# install_extensions: Install each missing extension
#
# Globals:
#   GH_ACTIONS_LOCK_VERSION - gh-actions-lock release tag to install
#   GH_AW_VERSION - gh-aw release tag to install
#
# Arguments:
#   None
#
# Outputs:
#   Warning on stderr when an install fails
#
# Returns:
#   0
#######################################
function install_extensions {
    command -v gh > /dev/null 2>&1 || return 0
    local installed
    installed="$(gh extension list 2> /dev/null || true)"
    if ! grep -q "github/gh-aw" <<< "${installed}"; then
        gh extension install github/gh-aw --pin "${GH_AW_VERSION}" || echo "[warn] gh extension install failed: github/gh-aw" >&2
    fi
    if ! grep -q "github/gh-actions-lock" <<< "${installed}"; then
        gh extension install github/gh-actions-lock --pin "${GH_ACTIONS_LOCK_VERSION}" \
            || echo "[warn] gh extension install failed: github/gh-actions-lock" >&2
    fi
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
#   See install_extensions
#
# Returns:
#   0
#######################################
function main {
    parse_arguments "$@"
    install_extensions
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
