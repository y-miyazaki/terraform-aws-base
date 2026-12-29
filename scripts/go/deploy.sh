#!/bin/bash
#######################################
# Description: Deploys Go Lambda functions to AWS using Serverless Framework
# This script handles the deployment process of Go Lambda functions by
# installing dependencies, building the project, and deploying to AWS.
#
# Usage: ./deploy.sh <stage>
#   options:
#     -h, --help      Display this help message
#   arguments:
#     <stage>    Deployment stage/environment (e.g., dev, staging, prod)
#
# Design Rules:
#   - The stage argument is required; usage errors exit 1 and --help exits 0.
#   - Dependencies are installed with npm ci so package-lock.json is never rewritten.
#   - Commands run through execute_command (array form, no shell string interpolation).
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
#   $1 - Error message to display (optional)
#
# Outputs:
#   Writes to stdout
#
# Returns:
#   Exits with code 1
#
# Usage:
#   show_usage "error message"
#
#######################################
function show_usage {
    local error_msg="${1:-}"

    if [ -n "$error_msg" ]; then
        echo "Error: $error_msg" >&2
        echo ""
    fi

    cat << EOF
Usage: $(basename "$0") <stage>

Description: Deploy Go Lambda functions to AWS using Serverless Framework.
This script handles the deployment process of Go Lambda functions by
installing dependencies, building the project, and deploying to AWS.

Arguments:
  stage       Deployment stage/environment (e.g., dev, staging, prod)

Examples:
  $0 dev
  $0 staging
  $0 prod
EOF
    if [ -n "$error_msg" ]; then
        exit 1
    fi
    exit 0
}

#######################################
# build_project: Build project
#
# Description:
#   Builds the Go Lambda project using make build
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
#   None (exits on failure)
#
# Usage:
#   build_project
#
#######################################
function build_project {
    log "INFO" "Building project..."
    if ! execute_command make build; then
        error_exit "Failed to build project"
    fi
}

#######################################
# deploy_to_aws: Deploy to AWS
#
# Description:
#   Deploys the built Lambda functions to AWS using Serverless Framework
#
# Globals:
#   None
#
# Arguments:
#   $1 - Deployment stage (dev, staging, prod)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   deploy_to_aws "dev"
#
#######################################
function deploy_to_aws {
    local stage="${1:-}"

    log "INFO" "Deploying to AWS ($stage)..."
    if ! execute_command make deploy "STAGE=${stage}"; then
        error_exit "Failed to deploy to $stage environment"
    fi
}

#######################################
# install_dependencies: Install dependencies
#
# Description:
#   Installs project dependencies using npm ci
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
#   None (exits on failure)
#
# Usage:
#   install_dependencies
#
#######################################
function install_dependencies {
    log "INFO" "Installing dependencies..."
    if ! execute_command npm ci; then
        error_exit "Failed to install dependencies"
    fi
}

#######################################
# validate_arguments: Validate input arguments
#
# Description:
#   Validates that required arguments are provided
#
# Globals:
#   None
#
# Arguments:
#   $1 - Deployment stage
#
# Outputs:
#   None
#
# Returns:
#   None (exits on validation failure)
#
# Usage:
#   validate_arguments "dev"
#
#######################################
function validate_arguments {
    local stage="${1:-}"

    if [ -z "$stage" ]; then
        show_usage "Stage argument is required"
    fi
}

#######################################
# main: Main process
#
# Description:
#   Main entry point that orchestrates the deployment process
#
# Globals:
#   None
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   None (exits with appropriate status code)
#
# Usage:
#   main "$@"
#
#######################################
function main {
    local stage="${1:-}"

    # Show usage if -h or --help is provided
    if [ "$stage" = "-h" ] || [ "$stage" = "--help" ]; then
        show_usage
    fi

    # A second argument (for example --dry-run) must not be dropped before a real deployment
    [[ $# -le 1 ]] || error_exit "Unexpected argument: $2"
    [[ $stage != -* ]] || error_exit "Unknown option: $stage"

    # Validate input arguments
    validate_arguments "$stage"

    require_dependencies "make" "npm"

    echo_section "Deploying Lambda functions to $stage environment"

    # Install dependencies
    install_dependencies

    # Build project
    build_project

    # Deploy to AWS
    deploy_to_aws "$stage"

    echo_section "Deployment completed successfully!"
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
