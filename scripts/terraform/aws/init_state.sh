#!/bin/bash
#######################################
# Description: Create an S3 bucket for Terraform remote state with secure defaults
#
# Usage: ./init_state.sh -r {region} -b {bucket name} [-s]
#   options:
#     -b {bucket name}   S3 bucket name (required)
#     -r {region}        AWS region for S3 bucket (required)
#     -s                 Add random hash suffix to bucket name for uniqueness
#     -h                 Show help
# Design Rules:
#   - Idempotent: safe to re-run if bucket already exists
#   - Secure defaults: block public access, versioning, encryption, lifecycle
#   - Clear logging and error handling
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
IS_BUCKET_AUTO_HASH=0
BUCKET=""
REGION=""
AWS_ACCOUNT_ID=""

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
#   $1 - Optional error message to display before help
#
# Outputs:
#   Writes help to stdout
#
# Returns:
#   Exits with status 0
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    local error_msg="${1:-}"

    if [ -n "$error_msg" ]; then
        error_exit "$error_msg"
    fi

    cat << EOF
Usage: $(basename "$0") -r {region} -b {bucket name} [options]

Description: Create S3 bucket for Terraform state management
             This script creates an S3 bucket for Terraform state management with proper security settings.
             You can optionally add a random hash suffix to the bucket name for uniqueness.

Options:
  -b {bucket name}          S3 bucket name
  -r {region}               AWS region for S3 bucket
  -s                        Add random hash suffix to bucket name
  -h                        Show this help message
Examples:
  $(basename "$0") -r us-east-1 -b my-terraform-state
  $(basename "$0") -r ap-northeast-1 -b terraform-state -s
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Description:
#   Parses command line arguments using getopts and validates required parameters
#
# Globals:
#   BUCKET - Set to the provided bucket name
#   REGION - Set to the provided AWS region
#   IS_BUCKET_AUTO_HASH - Set to 1 if hash suffix is requested
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if required parameters are missing
#
# Usage:
#   parse_arguments "$@"
#
#######################################
function parse_arguments {
    while getopts :b:r:sh opt; do
        case $opt in
            b) BUCKET=$OPTARG ;;
            r) REGION=$OPTARG ;;
            s) IS_BUCKET_AUTO_HASH=1 ;;
            h) show_usage ;;
            :) show_usage "Option -$OPTARG requires a value" ;;
            \?) show_usage "Invalid option: -$OPTARG" ;;
        esac
    done

    # Validate required parameters
    if [ -z "${BUCKET}" ]; then
        show_usage "Bucket name (-b) is required"
    fi

    if [ -z "${REGION}" ]; then
        show_usage "Region (-r) is required"
    fi

    # Every aws call below must target the requested region, not the CLI default
    export AWS_REGION="$REGION" AWS_DEFAULT_REGION="$REGION"
}

#######################################
# apply_bucket_policy: Apply bucket policy for Terraform state
#
# Description:
#   Applies a bucket policy template to restrict access to Terraform state files
#
# Globals:
#   SCRIPT_DIR - Script directory path
#   BUCKET - S3 bucket name
#   AWS_ACCOUNT_ID - AWS account ID
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if policy application fails
#
# Usage:
#   apply_bucket_policy
#
#######################################
function apply_bucket_policy {
    echo_section "Applying bucket policy"

    local policy_template="${SCRIPT_DIR}/files/init_state/terraform_state_policy.template.json"

    if [ -f "${policy_template}" ]; then
        log "INFO" "Creating bucket policy from template"
        local policy
        policy=$(sed "s/##BUCKET##/${BUCKET}/g; s/##AWS_ID##/${AWS_ACCOUNT_ID}/g" "${policy_template}")

        if ! echo "$policy" | aws s3api put-bucket-policy --bucket "${BUCKET}" --policy file:///dev/stdin; then
            error_exit "Failed to apply bucket policy"
        fi

        log "INFO" "Bucket policy applied successfully"
    else
        # Without the policy the bucket has no TLS-only deny: fail instead of reporting success
        error_exit "Policy template not found: ${policy_template}"
    fi
}

#######################################
# configure_bucket_security: Configure bucket security settings
#
# Description:
#   Configures security settings including public access block, versioning, encryption, and lifecycle
#
# Globals:
#   BUCKET - S3 bucket name
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with error if any configuration fails
#
# Usage:
#   configure_bucket_security
#
#######################################
function configure_bucket_security {
    echo_section "Configuring bucket security settings"

    # Block public access
    log "INFO" "Setting public access block"
    if ! aws s3api put-public-access-block --bucket "${BUCKET}" \
        --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"; then
        error_exit "Failed to set public access block"
    fi

    # Enable versioning
    log "INFO" "Enabling bucket versioning"
    if ! aws s3api put-bucket-versioning --bucket "${BUCKET}" \
        --versioning-configuration Status=Enabled; then
        error_exit "Failed to enable versioning"
    fi

    # Configure default encryption
    log "INFO" "Setting default encryption"
    if ! aws s3api put-bucket-encryption --bucket "${BUCKET}" \
        --server-side-encryption-configuration '{
      "Rules": [
        {
          "ApplyServerSideEncryptionByDefault": {
            "SSEAlgorithm": "AES256"
          }
        }
      ]
    }'; then
        error_exit "Failed to set bucket encryption"
    fi

    # Configure lifecycle management
    log "INFO" "Setting lifecycle configuration"
    if ! aws s3api put-bucket-lifecycle-configuration --bucket "${BUCKET}" \
        --lifecycle-configuration '{
        "Rules": [
            {
                "ID": "default",
                "Status": "Enabled",
                "Filter": {
                    "Prefix": ""
                },
                "AbortIncompleteMultipartUpload": {
                    "DaysAfterInitiation": 7
                }
            }
        ]
    }'; then
        error_exit "Failed to set lifecycle configuration"
    fi
}

#######################################
# create_s3_bucket: Create S3 bucket with region handling
#
# Description:
#   Creates an S3 bucket, handling the special case for us-east-1 region
#
# Globals:
#   BUCKET - S3 bucket name
#   REGION - AWS region
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Continues execution even if bucket creation fails (may already exist)
#
# Usage:
#   create_s3_bucket
#
#######################################
function create_s3_bucket {
    echo_section "Creating S3 bucket: $BUCKET"
    local create_args=(--bucket "${BUCKET}")

    # us-east-1 does not accept explicit LocationConstraint
    if [ "${REGION}" != "us-east-1" ]; then
        create_args+=(--create-bucket-configuration "LocationConstraint=${REGION}")
    fi

    # Tolerate only "already yours"; access denied or a name owned by another account must stop here,
    # otherwise the security settings below would be applied to a bucket we do not control
    local create_error
    if ! create_error=$(aws s3api create-bucket "${create_args[@]}" 2>&1); then
        if [[ $create_error == *BucketAlreadyOwnedByYou* ]]; then
            log "INFO" "S3 bucket already exists and is owned by this account. Proceeding with configuration."
        else
            error_exit "Failed to create S3 bucket ${BUCKET}: ${create_error}"
        fi
    else
        log "INFO" "S3 bucket created successfully"
    fi
}

#######################################
# display_completion_summary: Display completion summary
#
# Description:
#   Displays a summary of the completed setup including Terraform backend configuration
#
# Globals:
#   BUCKET - S3 bucket name
#   REGION - AWS region
#   AWS_ACCOUNT_ID - AWS account ID
#
# Arguments:
#   None
#
# Outputs:
#   completion information to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   display_completion_summary
#
#######################################
function display_completion_summary {
    echo_section "Setup Complete"
    echo "✅ Terraform state bucket configured successfully"
    echo ""
    echo "Bucket name:    ${BUCKET}"
    echo "AWS region:     ${REGION}"
    echo "AWS account:    ${AWS_ACCOUNT_ID}"
    echo ""
    echo "To use this state bucket in Terraform, add the following backend configuration:"
    echo ""
    cat << EOF
terraform {
  backend "s3" {
    bucket  = "${BUCKET}"
    key     = "path/to/terraform.tfstate"
    region  = "${REGION}"
    encrypt = true
  }
}
EOF
}

#######################################
# generate_bucket_name: Generate unique bucket name
#
# Description:
#   Appends a random hash suffix to the bucket name for uniqueness if requested
#
# Globals:
#   IS_BUCKET_AUTO_HASH - Flag indicating if hash should be added
#   BUCKET - S3 bucket name (modified in place)
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Modifies BUCKET variable if hash is requested
#
# Usage:
#   generate_bucket_name
#
#######################################
function generate_bucket_name {
    if [ $IS_BUCKET_AUTO_HASH -eq 1 ]; then
        echo_section "Generating unique bucket name"
        local random_hash
        random_hash=$(awk -v min=10000000 -v max=100000000 'BEGIN{srand(); print int(min+rand()*(max-min+1))}')
        BUCKET="${BUCKET}-${random_hash}"
        log "INFO" "Generated bucket name: $BUCKET"
    fi
}

#######################################
# verify_bucket_config: Verify bucket configuration
#
# Description:
#   Verifies the bucket configuration by checking location, versioning, and encryption
#
# Globals:
#   BUCKET - S3 bucket name
#
# Arguments:
#   None
#
# Outputs:
#   verification information, logs warnings if checks fail
#
# Returns:
#   0 on success
#
# Usage:
#   verify_bucket_config
#
#######################################
function verify_bucket_config {
    echo_section "Verifying bucket configuration"

    log "INFO" "Bucket location:"
    aws s3api get-bucket-location --bucket "${BUCKET}" || log "WARN" "Could not retrieve bucket location"

    log "INFO" "Bucket versioning:"
    aws s3api get-bucket-versioning --bucket "${BUCKET}" || log "WARN" "Could not retrieve versioning"

    log "INFO" "Bucket encryption:"
    aws s3api get-bucket-encryption --bucket "${BUCKET}" || log "WARN" "Could not retrieve encryption"
}

#######################################
# main: Main process
#
# Description:
#   Main function to execute the script logic for creating Terraform state bucket
#
# Globals:
#   BUCKET - S3 bucket name
#   REGION - AWS region
#   IS_BUCKET_AUTO_HASH - Flag for hash suffix
#   AWS_ACCOUNT_ID - AWS account ID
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
    # Parse command line arguments
    parse_arguments "$@"

    # Validate dependencies
    require_dependencies "aws" "jq"

    # Check AWS credentials before any AWS CLI usage
    check_aws_credentials || error_exit "AWS credentials are not set or invalid."

    # Generate unique bucket name if requested
    generate_bucket_name

    # Get AWS account ID
    AWS_ACCOUNT_ID=$(get_aws_account_id) || error_exit "Failed to retrieve AWS account ID. Check your AWS credentials."
    log "INFO" "AWS Account ID: ${AWS_ACCOUNT_ID}"

    # Create S3 bucket
    create_s3_bucket

    # Configure bucket security settings
    configure_bucket_security

    # Verify bucket configuration
    verify_bucket_config

    # Apply bucket policy
    apply_bucket_policy

    # Display completion summary
    display_completion_summary
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
