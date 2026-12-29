#!/bin/bash
#######################################
# Description: Upload Docker image to AWS ECR with authentication and build support
#
# Prerequisites:
#   - For build mode (no -i option): Dockerfile must exist at specified path
#   - For existing image mode (-i option): Docker image must exist locally
#   - AWS credentials must be configured (aws sts get-caller-identity must work)
#
# Usage: ./upload_ecr.sh [options] <repository_name>
#   options:
#     -h, --help       Display this help message
#     -v, --verbose    Enable verbose output
#     -d, --dry-run    Run in dry-run mode (no changes made)
#     -r, --region     AWS region (default: auto-detected via aws configure get region)
#     -i, --image      Existing image to upload (skips build, format: image:tag)
#     -p, --platform   Docker platform (default: linux/amd64)
#     -t, --tag        Image tag (default: latest)
#     -f, --file       Dockerfile path (default: ./Dockerfile)
#     -c, --context    Build context path (default: .)
#   arguments:
#     repository_name  Name of the ECR repository to upload to
#
# Output:
# - Docker image pushed to ECR repository
# - ECR image URI to stdout
#
# Design Rules:
# - Authenticates to ECR before any push operation
# - Supports both build-and-push and tag-and-push workflows
# - Validates AWS credentials before proceeding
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
AWS_REGION="${AWS_REGION:-}"
VERBOSE=false
DRY_RUN=false
EXISTING_IMAGE=""
DOCKER_PLATFORM="linux/amd64"
IMAGE_TAG="latest"
DOCKERFILE_PATH="./Dockerfile"
BUILD_CONTEXT="."
REPOSITORY_NAME=""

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
Usage: $(basename "$0") [options] <repository_name>

Description: Upload Docker image to AWS ECR with authentication and build support

Prerequisites:
  Build mode (no -i option):
    - Dockerfile must exist at specified path (default: ./Dockerfile)
    - Execute script from directory containing Dockerfile or use -f/-c options
  Existing image mode (-i option):
    - Docker image must exist locally
  Both modes:
    - AWS credentials must be configured

Options:
  -h, --help       Display this help message
  -v, --verbose    Enable verbose output
  -d, --dry-run    Run in dry-run mode (no changes made)
  -r, --region     AWS region (default: auto-detected via aws configure)
  -i, --image      Existing image to upload (skips build, format: image:tag)
  -p, --platform   Docker platform (default: linux/amd64)
  -t, --tag        Image tag (default: latest)
  -f, --file       Dockerfile path (default: ./Dockerfile)
  -c, --context    Build context path (default: .)

Examples:
  # Build and upload new image (requires Dockerfile in current directory)
  $(basename "$0") my-app-repo

  # Upload existing local image
  $(basename "$0") -i my-app:v1.0.0 my-app-repo

  # Build with custom Dockerfile and region
  $(basename "$0") -r us-east-1 -t v1.0.0 my-app-repo

  # Build with custom platform
  $(basename "$0") -p linux/arm64 my-app-repo

  # Build with custom Dockerfile and context path
  $(basename "$0") -f ./docker/Dockerfile -c ./docker my-app-repo
EOF
    exit "${1:-0}"
}

#######################################
# parse_arguments: Parse command line arguments
#
# Description:
#   Parses command line arguments and validates required repository name
#
# Globals:
#   AWS_REGION - Set to specified AWS region
#   VERBOSE - Set to true if verbose mode enabled
#   DRY_RUN - Set to true if dry-run mode enabled
#   EXISTING_IMAGE - Set to existing image name if specified
#   DOCKER_PLATFORM - Set to specified Docker platform
#   IMAGE_TAG - Set to specified image tag
#   DOCKERFILE_PATH - Set to specified Dockerfile path
#   BUILD_CONTEXT - Set to specified build context
#   REPOSITORY_NAME - Set to specified repository name
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if repository name is missing or unknown arguments provided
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
                export VERBOSE
                shift
                ;;
            -d | --dry-run)
                DRY_RUN=true
                shift
                ;;
            -r | --region)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                AWS_REGION="$2"
                shift 2
                ;;
            -i | --image)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                EXISTING_IMAGE="$2"
                shift 2
                ;;
            -p | --platform)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                DOCKER_PLATFORM="$2"
                shift 2
                ;;
            -t | --tag)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                IMAGE_TAG="$2"
                shift 2
                ;;
            -f | --file)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                DOCKERFILE_PATH="$2"
                shift 2
                ;;
            -c | --context)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                BUILD_CONTEXT="$2"
                shift 2
                ;;
            -*)
                error_exit "Unknown option: $1"
                ;;
            *)
                # Process repository name
                if [[ -z ${REPOSITORY_NAME} ]]; then
                    REPOSITORY_NAME="$1"
                else
                    error_exit "Unexpected argument: $1"
                fi
                shift
                ;;
        esac
    done

    # Validate required arguments
    if [[ -z ${REPOSITORY_NAME} ]]; then
        echo "Error: Repository name is required" >&2
        show_usage 1
    fi
}

#######################################
# authenticate_ecr: Authenticate to ECR
#
# Description:
#   Authenticates Docker to AWS ECR registry using AWS credentials
#
# Globals:
#   AWS_REGION - AWS region for ECR registry
#   DRY_RUN - Whether to run in dry-run mode
#
# Arguments:
#   None
#
# Outputs:
#   the ECR registry URL
#
# Returns:
#   0 on success
#
# Usage:
#   registry_url=$(authenticate_ecr)
#
#######################################
function authenticate_ecr {
    local account_id
    local registry_url

    log "INFO" "Getting AWS account ID..."
    account_id=$(get_aws_account_id) || error_exit "Failed to get AWS account ID"

    registry_url="${account_id}.dkr.ecr.${AWS_REGION}.amazonaws.com"

    log "INFO" "Using registry URL: $registry_url"
    log "INFO" "AWS Region: $AWS_REGION"

    log "INFO" "Authenticating Docker to ECR registry: $registry_url"

    if [[ $DRY_RUN == "true" ]]; then
        log "INFO" "DRY RUN: Would authenticate to ECR registry: $registry_url"
        echo "$registry_url"
        return 0
    fi

    # Debug: Show current AWS identity and region
    log "INFO" "Current AWS identity: $(aws sts get-caller-identity --query 'Arn' --output text 2> /dev/null || echo 'Failed to get identity')"
    log "INFO" "Using AWS region: $AWS_REGION"

    # Get ECR login password first, then pipe to docker login
    local login_password
    log "INFO" "Getting ECR login password..."
    if ! login_password=$(aws ecr get-login-password --region "$AWS_REGION" 2>&1); then
        log "ERROR" "Failed to get ECR login password: $login_password"
        error_exit "Failed to get ECR login password"
    fi

    log "INFO" "Authenticating Docker with ECR..."
    if ! echo "$login_password" | docker login --username AWS --password-stdin "$registry_url" > /dev/null 2>&1; then
        error_exit "Failed to authenticate to ECR registry"
    fi

    echo "$registry_url"
}

#######################################
# build_docker_image: Build and tag Docker image
#
# Description:
#   Builds a Docker image with specified parameters and tags it for ECR
#
# Globals:
#   DOCKER_PLATFORM - Docker platform to build for
#   IMAGE_TAG - Image tag to use
#   DOCKERFILE_PATH - Path to Dockerfile
#   BUILD_CONTEXT - Build context path
#   DRY_RUN - Whether to run in dry-run mode
#
# Arguments:
#   $1 - Repository name
#   $2 - ECR registry URL
#
# Outputs:
#   the full image name (registry/repository:tag)
#
# Returns:
#   0 on success
#
# Usage:
#   full_image_name=$(build_docker_image "$repo" "$registry_url")
#
#######################################
function build_docker_image {
    local repository_name="$1"
    local registry_url="$2"
    local full_image_name="${registry_url}/${repository_name}:${IMAGE_TAG}"

    log "INFO" "Building Docker image for platform: $DOCKER_PLATFORM"
    log "INFO" "Image will be tagged as: $full_image_name"

    log "INFO" "Docker build context: $(pwd)"
    log "INFO" "Repository: $repository_name"
    log "INFO" "Registry: $registry_url"
    log "INFO" "Tag: $IMAGE_TAG"
    log "INFO" "Dockerfile: $DOCKERFILE_PATH"
    log "INFO" "Build context: $BUILD_CONTEXT"

    if [[ $DRY_RUN == "true" ]]; then
        log "INFO" "DRY RUN: Would build and tag Docker image: $full_image_name"
        log "INFO" "DRY RUN: Would use Dockerfile: $DOCKERFILE_PATH"
        log "INFO" "DRY RUN: Would use build context: $BUILD_CONTEXT"
        echo "$full_image_name"
        return 0
    fi

    # Build multi-platform image with specified Dockerfile and context
    # The caller captures stdout for the image name, and a legacy builder prints its steps there
    if ! docker build --platform "$DOCKER_PLATFORM" -f "$DOCKERFILE_PATH" -t "$full_image_name" "$BUILD_CONTEXT" >&2; then
        error_exit "Failed to build Docker image"
    fi

    log "INFO" "Docker image built successfully: $full_image_name"
    echo "$full_image_name"
}

#######################################
# push_docker_image: Push Docker image to ECR
#
# Description:
#   Pushes the built Docker image to AWS ECR
#
# Globals:
#   DRY_RUN - Whether to run in dry-run mode
#
# Arguments:
#   $1 - Full image name (registry/repository:tag)
#
# Outputs:
#   None
#
# Returns:
#   None
#
# Usage:
#   push_docker_image "$full_image_name"
#
#######################################
function push_docker_image {
    local full_image_name="$1"

    log "INFO" "Pushing Docker image to ECR: $full_image_name"

    if [[ $DRY_RUN == "true" ]]; then
        log "INFO" "DRY RUN: Would push Docker image: $full_image_name"
        return 0
    fi

    if ! docker push "$full_image_name"; then
        error_exit "Failed to push Docker image to ECR"
    fi

    log "INFO" "Docker image pushed successfully: $full_image_name"
}

#######################################
# tag_existing_image: Tag an existing Docker image for ECR
#
# Description:
#   Tags an existing local Docker image with ECR registry URL and pushes it to ECR
#   without rebuilding
#
# Globals:
#   IMAGE_TAG - Image tag to use in ECR (default: latest)
#   DRY_RUN - Whether to run in dry-run mode
#
# Arguments:
#   $1 - Repository name
#   $2 - ECR registry URL
#   $3 - Existing image name (format: image:tag)
#
# Outputs:
#   the full image name (registry/repository:tag)
#
# Returns:
#   0 on success
#
# Usage:
#   full_image_name=$(tag_existing_image "$repo" "$registry_url" "$existing_image")
#
#######################################
function tag_existing_image {
    local repository_name="$1"
    local registry_url="$2"
    local existing_image="$3"
    local full_image_name="${registry_url}/${repository_name}:${IMAGE_TAG}"

    log "INFO" "Tagging existing Docker image for ECR upload"
    log "INFO" "Source image: $existing_image"
    log "INFO" "Target image: $full_image_name"

    if [[ $DRY_RUN == "true" ]]; then
        log "INFO" "DRY RUN: Would tag image '$existing_image' as '$full_image_name'"
        echo "$full_image_name"
        return 0
    fi

    # Verify source image exists
    if ! docker image inspect "$existing_image" > /dev/null 2>&1; then
        error_exit "Source image not found: $existing_image"
    fi

    # Tag the existing image for ECR
    if ! docker tag "$existing_image" "$full_image_name"; then
        error_exit "Failed to tag Docker image"
    fi

    log "INFO" "Docker image tagged successfully: $full_image_name"
    echo "$full_image_name"
}

#######################################
# validate_build_requirements: Validate that build requirements are met
#
# Description:
#   Validates that Dockerfile exists and build context is accessible
#
# Globals:
#   DOCKERFILE_PATH - Path to Dockerfile to validate
#   BUILD_CONTEXT - Build context path to validate
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if validation fails
#
# Usage:
#   validate_build_requirements
#
#######################################
function validate_build_requirements {
    if [[ ! -f $DOCKERFILE_PATH ]]; then
        error_exit "Dockerfile not found at: $DOCKERFILE_PATH\nPlease ensure Dockerfile exists or use -f option to specify correct path"
    fi

    if [[ ! -d $BUILD_CONTEXT ]]; then
        error_exit "Build context directory not found at: $BUILD_CONTEXT\nPlease ensure directory exists or use -c option to specify correct path"
    fi

    log "INFO" "Validated build requirements: Dockerfile: $DOCKERFILE_PATH, Context: $BUILD_CONTEXT"
}

#######################################
# main: Main process
#
# Description:
#   Main function to execute the script logic for uploading Docker image to ECR
#
# Globals:
#   REPOSITORY_NAME - ECR repository name
#   AWS_REGION - AWS region
#   DOCKER_PLATFORM - Docker platform
#   IMAGE_TAG - Image tag
#   DOCKERFILE_PATH - Dockerfile path
#   BUILD_CONTEXT - Build context path
#   DRY_RUN - Whether to run in dry-run mode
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

    # Record start time
    start_time=$(date +%s)

    # Validate dependencies
    require_dependencies "aws" "docker" "jq"

    # Check AWS credentials before any AWS CLI usage
    check_aws_credentials || error_exit "AWS credentials are not set or invalid. Please configure your AWS CLI credentials."

    # Auto-detect AWS_REGION from AWS CLI if not provided
    AWS_REGION="${AWS_REGION:-$(get_aws_region)}"

    # Log script start
    echo_section "Starting ECR upload process"
    log "INFO" "Repository: $REPOSITORY_NAME"
    log "INFO" "Region: $AWS_REGION"

    if [[ -z $EXISTING_IMAGE ]]; then
        log "INFO" "Mode: Build and upload"
        log "INFO" "Platform: $DOCKER_PLATFORM"
        log "INFO" "Tag: $IMAGE_TAG"
        log "INFO" "Dockerfile: $DOCKERFILE_PATH"
        log "INFO" "Build context: $BUILD_CONTEXT"
    else
        log "INFO" "Mode: Use existing image"
        log "INFO" "Existing image: $EXISTING_IMAGE"
        log "INFO" "ECR tag: $IMAGE_TAG"
    fi

    if [[ $DRY_RUN == "true" ]]; then
        log "INFO" "Running in dry-run mode, no changes will be made"
    fi

    # Set AWS region
    export AWS_DEFAULT_REGION="$AWS_REGION"

    # Validate requirements before proceeding
    if [[ -z $EXISTING_IMAGE ]]; then
        # Build mode: validate Dockerfile and context
        validate_build_requirements
    fi

    # Step 1: Authenticate to ECR and get registry URL
    local registry_url
    registry_url=$(authenticate_ecr)

    # Step 2: Build or tag existing image
    local full_image_name
    if [[ -z $EXISTING_IMAGE ]]; then
        full_image_name=$(build_docker_image "$REPOSITORY_NAME" "$registry_url")
    else
        full_image_name=$(tag_existing_image "$REPOSITORY_NAME" "$registry_url" "$EXISTING_IMAGE")
    fi

    # Step 3: Push image to ECR (ECR repository will be created automatically if it doesn't exist)
    push_docker_image "$full_image_name"

    # Record end time and calculate elapsed time
    end_time=$(date +%s)
    elapsed=$((end_time - start_time))
    log "INFO" "ECR upload completed in ${elapsed} seconds"

    echo_section "ECR upload completed successfully"
    log "INFO" "Image available at: $full_image_name"
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
