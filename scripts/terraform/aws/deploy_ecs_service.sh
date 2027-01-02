#!/bin/bash
#######################################
# Description: Deploy ECS service using ecspresso
#
# Usage: ./deploy_ecs_service.sh [options] [action]
#   actions:
#     deploy   Deploy ECS service with auto-scaling configuration (default)
#     destroy  Destroy ECS service
#     verify   Verify ECS service configuration
#   options:
#     -h, --help             Display this help message
#     -e, --env ENV          Target environment: dev,stg,prd (default: dev)
#     -p, --path PATH        Path to ECS service directory (required)
#     -r, --region REGION    AWS region (default: auto-detected via aws configure get region)
#
# Output:
# - ECS service deployment status to stdout
# - Exit code 0 on success, non-zero on failure
#
# Design Rules:
# - Uses ecspresso for ECS service management
# - Validates AWS credentials and region before deployment
# - Supports deploy, destroy, and verify actions
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Load all-in-one library
# shellcheck source=../../lib/all.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../lib/all.sh"

#######################################
# Global variables
#######################################
ACTION="deploy"
ACCOUNT_ID=""
AWS_REGION="${AWS_REGION:-}"
SERVICE_NAME=""
ENV="dev"
SERVICE_PATH=""

#######################################
# show_usage: Display script usage information
#
# Description:
#   Displays usage information for the script, including actions, options, and examples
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
#   Exits with status 0
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << EOF
Usage: $(basename "$0") [options] [action]

Description: Deploy ECS service using ecspresso

Actions:
  deploy   Deploy ECS service with auto-scaling configuration (default)
  destroy  Destroy ECS service
  verify   Verify ECS service configuration

Options:
  -h, --help             Display this help message
  -e, --env ENV          Target environment: dev,stg,prd (default: dev)
  -p, --path PATH        Path to ECS service directory (required)
  -r, --region REGION    AWS region (default: auto-detected via aws configure)

Examples:
  $(basename "$0") -p ecs/ecs-service/test-server
  $(basename "$0") -p ecs/ecs-service/test-server -e prd deploy
  $(basename "$0") --path ecs/ecs-service/test-server --env dev verify
EOF
    exit "${1:-0}"
}

#######################################
# parse_arguments: Parse command line arguments
#
# Description:
#   Parses command line arguments and validates required options
#
# Globals:
#   ACTION       - Set to the provided action (deploy, verify, destroy)
#   AWS_REGION   - Set to the provided AWS region
#   ENV          - Set to the provided target environment
#   SERVICE_PATH - Set to the provided ECS service directory path
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if required options are missing or unknown arguments are given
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
            -e | --env)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                ENV="$2"
                shift 2
                ;;
            -p | --path)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                SERVICE_PATH="$2"
                shift 2
                ;;
            -r | --region)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                AWS_REGION="$2"
                shift 2
                ;;
            -*)
                error_exit "Unknown option: $1"
                ;;
            deploy | destroy | verify)
                ACTION="$1"
                shift
                ;;
            *)
                error_exit "Unexpected argument: $1"
                ;;
        esac
    done

    # Validate required arguments
    if [[ -z ${SERVICE_PATH} ]]; then
        echo "Error: --path is required" >&2
        show_usage 1
    fi
}

#######################################
# deploy_service: Deploy ECS service with auto-scaling configuration
#
# Description:
#   Step 1: Checks diffs to determine what has changed
#   Step 2: If changes detected, reads auto-scaling configuration from the
#           environment-specific jsonnet file and deploys using ecspresso
#   Skips deploy if no changes detected (prevents unnecessary task definition
#   revisions and deployment cycles)
#
# Globals:
#   ACCOUNT_ID - AWS account ID
#   AWS_REGION - AWS region
#   ENV        - Target environment name
#   SERVICE_NAME - ECS service name
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with status 0 if no changes detected, non-zero on failure
#
# Usage:
#   deploy_service
#
#######################################
function deploy_service {
    # Read the config via service-config.entry.jsonnet (includes globalConfig defaults)
    local service_config
    service_config=$(jsonnet \
        -V ENV="$ENV" \
        -V NAME="$SERVICE_NAME" \
        -V ACCOUNT_ID="$ACCOUNT_ID" \
        -V AWS_REGION="$AWS_REGION" \
        "../../templates/service-config.entry.jsonnet")

    # Before the diff check: an existing log group needs the retention even when the service is unchanged
    set_task_log_retention "$service_config"

    echo_section "Checking diffs before deploy"

    # Check for changes in task definition or service definition
    # Empty stdout = no changes, non-zero exit = error (first deploy)
    local diff_output
    if diff_output=$(ecspresso diff \
        --config ecspresso.jsonnet \
        --ext-str ENV="$ENV" \
        --ext-str NAME="$SERVICE_NAME" \
        --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
        --ext-str AWS_REGION="$AWS_REGION" 2>&1); then
        # Filter out log messages to get actual diff content
        local actual_diff
        actual_diff=$(echo "$diff_output" | grep -v "^\[" | grep -v "^20[0-9][0-9]" | grep -v "^\s*$" || true)

        if [[ -z $actual_diff ]]; then
            log "INFO" "Service definition: no changes detected, skipping deploy"
            return 0
        else
            log "INFO" "Service definition has changes:"
            echo "$actual_diff"
        fi
    else
        log "INFO" "Task definition: cannot compare (may be first deploy), will deploy"
    fi

    echo_section "Deploying ECS service"

    local min_capacity max_capacity
    min_capacity=$(echo "$service_config" | jq -r '.auto_scaling.min_capacity')
    max_capacity=$(echo "$service_config" | jq -r '.auto_scaling.max_capacity')

    log "INFO" "Auto-scaling: min=${min_capacity}, max=${max_capacity}"

    ecspresso deploy \
        --config ecspresso.jsonnet \
        --ext-str ENV="$ENV" \
        --ext-str NAME="$SERVICE_NAME" \
        --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
        --ext-str AWS_REGION="$AWS_REGION" \
        --auto-scaling-min="$min_capacity" \
        --auto-scaling-max="$max_capacity"

    log "INFO" "Deployment completed"
}

#######################################
# destroy_service: Destroy ECS service
#
# Description:
#   Destroys the ECS service using ecspresso destroy
#
# Globals:
#   ACCOUNT_ID - AWS account ID
#   AWS_REGION - AWS region
#   ENV        - Target environment name
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with non-zero status on failure
#
# Usage:
#   destroy_service
#
#######################################
function destroy_service {
    ecspresso destroy \
        --config ecspresso.jsonnet \
        --ext-str ENV="$ENV" \
        --ext-str NAME="$SERVICE_NAME" \
        --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
        --ext-str AWS_REGION="$AWS_REGION"

    log "INFO" "Destroy completed"
}

#######################################
# verify_service: Verify ECS service configuration
#
# Description:
#   Verifies that the ECS service configuration is valid using ecspresso verify
#
# Globals:
#   ACCOUNT_ID - AWS account ID
#   AWS_REGION - AWS region
#   ENV        - Target environment name
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with non-zero status on failure
#
# Usage:
#   verify_service
#
#######################################
function verify_service {
    ecspresso verify \
        --config ecspresso.jsonnet \
        --ext-str ENV="$ENV" \
        --ext-str NAME="$SERVICE_NAME" \
        --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
        --ext-str AWS_REGION="$AWS_REGION"

    log "INFO" "Verify completed"
}

#######################################
# main: Main process
#
# Description:
#   Main function to execute the ECS service deployment workflow
#
# Globals:
#   ACTION       - Action to perform (deploy, verify, destroy)
#   ACCOUNT_ID   - AWS account ID
#   AWS_REGION   - AWS region
#   ENV          - Target environment name
#   SERVICE_PATH - Path to ECS service directory
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   Exits with status 0 on success, non-zero on failure
#
# Usage:
#   main "$@"
#
#######################################
function main {
    # Parse arguments
    parse_arguments "$@"

    # Validate required dependencies
    require_dependencies "aws" "ecspresso" "jq" "jsonnet"

    # Check AWS credentials before any AWS CLI usage
    check_aws_credentials || error_exit "AWS credentials are not set or invalid."

    # Auto-detect ACCOUNT_ID and AWS_REGION from AWS CLI
    ACCOUNT_ID=$(get_aws_account_id) || error_exit "Failed to get AWS account ID"
    AWS_REGION="${AWS_REGION:-$(get_aws_region)}"
    # Child tools (sam, ecspresso, ecschedule) read the region from the environment
    export AWS_REGION

    # Resolve service path to absolute path
    local abs_path
    abs_path="$(cd "${SERVICE_PATH}" 2> /dev/null && pwd)" \
        || error_exit "Service path does not exist: ${SERVICE_PATH}"

    echo_section "${ACTION}: ECS service in ${abs_path} -> ${ENV}"
    log "INFO" "Account ID: ${ACCOUNT_ID}"
    log "INFO" "Region: ${AWS_REGION}"

    # Change to service directory so ecspresso can find ecspresso.jsonnet and env/
    cd "${abs_path}"

    # Resolve service name from directory name (matches registry.jsonnet key)
    SERVICE_NAME=$(basename "${abs_path}")
    log "INFO" "Service name: ${SERVICE_NAME}"

    case "$ACTION" in
        deploy)
            deploy_service
            ;;
        destroy)
            destroy_service
            ;;
        verify)
            verify_service
            ;;
        *)
            error_exit "Unknown action: ${ACTION}. Use: deploy, destroy, verify"
            ;;
    esac

    echo_section "Process completed successfully"
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
