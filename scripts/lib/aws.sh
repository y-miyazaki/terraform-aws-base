#!/bin/bash
#######################################
# Description: AWS-specific utility functions for shell scripts
#
# Usage: source /path/to/scripts/lib/aws.sh
#
# This library provides AWS-related functions:
# - JSON parsing with jq
# - AWS CLI wrapper functions
# - Resource ARN parsing utilities
# - AWS region and account utilities
# - AWS credentials validation (check_aws_credentials)
#
# Output:
# - None (library file, sourced by other scripts)
#
# Design Rules:
# - Requires common.sh to be loaded first
# - Requires aws CLI and jq as external dependencies
#######################################

# Ensure common.sh is loaded for logging functions
if ! declare -f log > /dev/null 2>&1; then
    # Try to source common.sh from the same directory
    # Private name: do not overwrite the caller's SCRIPT_DIR
    _LIB_COMMON_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    # shellcheck source=./common.sh
    # shellcheck disable=SC1091
    source "${_LIB_COMMON_DIR}/common.sh"
    unset _LIB_COMMON_DIR
fi

#######################################
# aws_paginate_items: Paginate AWS list calls
#
# Description:
#   Handles pagination for AWS CLI list operations that use NextToken
#
# Globals:
#   None
#
# Arguments:
#   $1 - jq array key for extracting items
#   $@ - AWS CLI command and arguments
#
# Outputs:
#   Writes each JSON array item line-by-line to stdout
#
# Returns:
#   0 on success. A failed AWS CLI call (after the --max-results to --max-items fallback)
#   stops pagination and returns that call's non-zero status; items of earlier pages were
#   already written to stdout.
#
# Usage:
#   aws_paginate_items 'UserPools' aws cognito-idp list-user-pools --region us-east-1
#
#######################################
function aws_paginate_items {
    local jq_key="$1"
    shift
    local cmd_args=("$@")
    local max_results=60
    local next_token=""
    local out
    # Default preference: try --max-results (Cognito) first, fall back to --max-items
    local use_max_results=1

    while true; do
        # Try preferring --max-results; fall back to --max-items if unsupported
        if [[ ${cmd_args[1]:-} == "dynamodb" && (${cmd_args[2]:-} == "list-tables" || ${cmd_args[2]:-} == "list-global-tables") ]]; then
            # Special-case DynamoDB pagination which uses ExclusiveStartTableName/ExclusiveStartGlobalTableName and
            # returns LastEvaluatedTableName/LastEvaluatedGlobalTableName. We handle both list-tables and list-global-tables.
            local start_param
            local last_eval_key
            if [[ ${cmd_args[2]} == "list-global-tables" ]]; then
                start_param="--exclusive-start-global-table-name"
                last_eval_key='.LastEvaluatedGlobalTableName'
            else
                start_param="--exclusive-start-table-name"
                last_eval_key='.LastEvaluatedTableName'
            fi

            if [[ -n $next_token ]]; then
                out=$(aws_retry_exec "${cmd_args[@]}" "$start_param" "$next_token" --output json 2> /dev/null) || return $?
            else
                out=$(aws_retry_exec "${cmd_args[@]}" --output json 2> /dev/null) || return $?
            fi

            # Print each array item (if present) as a compact JSON object line
            if [[ -n $out ]]; then
                echo "$out" | jq -c ".${jq_key}[]?" 2> /dev/null || true
            fi

            next_token="$(echo "$out" | jq -r "$last_eval_key // empty" 2> /dev/null || true)"
            if [[ -z $next_token ]]; then
                break
            fi
            continue
        fi

        # Special-case S3 list-objects-v2 which uses ContinuationToken
        if [[ ${cmd_args[1]:-} == "s3api" && ${cmd_args[2]:-} == "list-objects-v2" ]]; then
            if [[ -n $next_token ]]; then
                out=$(aws_retry_exec "${cmd_args[@]}" --continuation-token "$next_token" --output json 2> /dev/null) || return $?
            else
                out=$(aws_retry_exec "${cmd_args[@]}" --output json 2> /dev/null) || return $?
            fi

            if [[ -n $out ]]; then
                echo "$out" | jq -c ".${jq_key}[]?" 2> /dev/null || true
            fi

            next_token="$(echo "$out" | jq -r '.NextContinuationToken // empty' 2> /dev/null || true)"
            if [[ -z $next_token ]]; then
                break
            fi
            continue
        fi

        if [[ $use_max_results -eq 1 ]]; then
            # A failed call (command rejects --max-results) switches to --max-items; a failure of the
            # --max-items call is a real error and is propagated
            local page_args=(--max-results "$max_results")
            [[ -n $next_token ]] && page_args+=(--next-token "$next_token")
            local page_rc=0
            out=$(aws_retry_exec 1 "${cmd_args[@]}" "${page_args[@]}" --output json 2> /dev/null) || page_rc=$?
            if ((page_rc != 0)); then
                # Tokens of the two parameter families are not interchangeable: only the first page may fall back
                if [[ -n $next_token ]]; then
                    return "$page_rc"
                fi
                use_max_results=0
            fi
        fi
        if [[ $use_max_results -eq 0 ]]; then
            local page_args=(--max-items "$max_results")
            [[ -n $next_token ]] && page_args+=(--starting-token "$next_token")
            out=$(aws_retry_exec 1 "${cmd_args[@]}" "${page_args[@]}" --output json 2> /dev/null) || return $?
        fi

        # Print each array item (if present) as a compact JSON object line
        if [[ -n $out ]]; then
            echo "$out" | jq -c ".${jq_key}[]?" 2> /dev/null || true
        fi

        # Use common token names used by AWS (NextToken, NextMarker, NextContinuationToken)
        next_token="$(echo "$out" | jq -r '.NextToken // .NextMarker // .NextContinuationToken // empty' 2> /dev/null || true)"
        if [[ -z $next_token ]]; then
            break
        fi
    done

}

#######################################
# aws_retry_exec: Execute AWS CLI with retry/backoff
#
# Description:
#   Executes AWS CLI commands with automatic retry and exponential backoff
#
# Globals:
#   None
#
# Arguments:
#   $1 - max retries (optional, defaults to 3)
#   $@ - AWS CLI command and arguments
#
# Outputs:
#   Writes command result (stdout only) to stdout; CLI stderr is forwarded to stderr on
#   success so warnings never end up inside JSON, and logged on failure
#
# Returns:
#   0 on success, non-zero on failure
#
# Usage:
#   result=$(aws_retry_exec aws s3 ls)
#
#######################################
function aws_retry_exec {
    # aws_retry_exec [max_retries] <cmd...>
    # If first argument is a positive integer, treat it as max_retries.
    local max_retries=3
    if [[ $# -gt 0 && $1 =~ ^[0-9]+$ ]]; then
        max_retries="$1"
        shift
    fi

    local cmd=("$@")
    local attempt=1
    local delay=2
    local output
    local errput
    local errfile
    local rc

    while true; do
        errfile="$(mktemp)"
        log "DEBUG" "aws_retry_exec attempt $attempt cmd: ${cmd[*]}" >&2
        rc=0
        # stderr is kept apart from stdout so CLI warnings never end up inside JSON output
        output=$("${cmd[@]}" 2> "$errfile") || rc=$?
        errput="$(< "$errfile")"
        rm -f "$errfile"
        if ((rc == 0)); then
            [[ -n $errput ]] && echo "$errput" >&2
            echo "$output"
            return 0
        fi
        # Failure diagnostics and error-name detection need both streams
        output="${output}${errput:+$'\n'}${errput}"

        # Detect common non-retryable client errors from AWS CLI output and abort retries.
        # AWS CLI often prints: "An error occurred (ErrorName) when calling the OperationName operation: message"
        # Try to extract the ErrorName via text parsing first, then fall back to JSON Error.Code.
        local non_retryable_error
        non_retryable_error=$(echo "$output" | sed -n 's/.*An error occurred (\([^)]*\)).*/\1/p' 2> /dev/null || true)
        if [[ -z $non_retryable_error ]]; then
            non_retryable_error=$(echo "$output" | jq -r '.Error.Code // empty' 2> /dev/null || true)
        fi
        if [[ -n $non_retryable_error ]]; then
            case "$non_retryable_error" in
                AccessDenied* | UnauthorizedOperation | Unauthorized* | Validation* | InvalidParameter* | InvalidArgument* | MissingParameter* | BadRequest* | ResourceNotFound* | NoSuchKey | NotFound*)
                    log "ERROR" "aws_retry_exec: non-retryable error detected ($non_retryable_error). Aborting: ${cmd[*]}" >&2
                    log "ERROR" "Output: $output" >&2
                    return $rc
                    ;;
            esac
        fi
        if ((attempt >= max_retries)); then
            log "ERROR" "aws_retry_exec failed after $attempt attempts (exit: $rc): ${cmd[*]}" >&2
            log "ERROR" "Output: $output" >&2
            return $rc
        fi

        log "WARN" "aws_retry_exec: attempt $attempt/$max_retries failed (exit: $rc). Retrying in ${delay}s: ${cmd[*]}" >&2
        sleep $delay
        attempt=$((attempt + 1))
        delay=$((delay * 2))
    done
}

#######################################
# aws_safe_exec: Safely execute AWS CLI command with error handling
#
# Description:
#   Executes AWS CLI commands with proper error handling and logging
#
# Globals:
#   None
#
# Arguments:
#   $@ - AWS CLI command and arguments
#
# Outputs:
#   Writes command result to stdout
#
# Returns:
#   0 on success, non-zero on error
#
# Usage:
#   result=$(aws_safe_exec aws s3 ls)
#
#######################################
function aws_safe_exec {
    # This function accepts either a single string command or an array-style command
    # Usage: aws_safe_exec "aws s3 ls --region us-east-1"
    #    or: aws_safe_exec aws s3 ls --region us-east-1
    local output
    local exit_code

    if [[ $# -eq 0 ]]; then
        log "ERROR" "aws_safe_exec: no command provided" >&2
        return 1
    fi

    # If more than one argument, execute safely as an array to avoid word-splitting
    if [[ $# -gt 1 ]]; then
        log "DEBUG" "Executing AWS CLI: $*" >&2
        if output=$("${@}" 2>&1); then
            echo "$output"
            return 0
        else
            exit_code=$?
            log "ERROR" "AWS CLI command failed (exit code: $exit_code): $*" >&2
            log "ERROR" "Output: $output" >&2
            return $exit_code
        fi
    fi

    # Single-string command: run under bash -c (keeps backward compatibility)
    local cmd_string="$1"
    log "DEBUG" "Executing AWS CLI (shell): $cmd_string" >&2
    if output=$(bash -c "$cmd_string" 2>&1); then
        echo "$output"
        return 0
    else
        exit_code=$?
        log "ERROR" "AWS CLI command failed (exit code: $exit_code): $cmd_string" >&2
        log "ERROR" "Output: $output" >&2
        return $exit_code
    fi
}

#######################################
# check_aws_credentials: Check AWS CLI credentials and identity
#
# Description:
#   Validates AWS credentials by attempting to get caller identity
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
#   0 if credentials are valid, 1 if invalid
#
# Usage:
#   check_aws_credentials
#
#######################################
function check_aws_credentials {
    local identity
    identity=$(aws sts get-caller-identity --query 'Arn' --output text 2> /dev/null)
    if [[ -z $identity || $identity == "null" ]]; then
        log "ERROR" "AWS credentials are not set or invalid."
        return 1
    fi
    log "INFO" "AWS identity: $identity"
    return 0
}

#######################################
# extract_jq_array: Extract array values using jq
#
# Description:
#   Extracts array values from JSON using jq and joins them with a separator
#
# Globals:
#   None
#
# Arguments:
#   $1 - JSON data
#   $2 - jq query for array
#   $3 - default value (optional, defaults to "N/A")
#   $4 - separator (optional, defaults to ",")
#
# Outputs:
#   Comma-separated values or custom separator-separated values to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   result=$(extract_jq_array "$json" ".items[]")
#
#######################################
function extract_jq_array {
    local json_data="$1"
    local jq_query="$2"
    local default_value="${3:-N/A}"
    local separator="${4:-,}"

    # Handle empty JSON data
    if [[ -z $json_data || $json_data == "null" ]]; then
        echo "$default_value"
        return 0
    fi

    # Execute jq query to get array and join with separator
    local result
    if result=$(echo "$json_data" | jq -r "${jq_query} | if type == \"array\" then join(\"${separator}\") else . end" 2> /dev/null); then
        # Handle null, empty, or array results
        if [[ -z $result || $result == "null" || $result == "[]" ]]; then
            echo "$default_value"
        else
            # For comma separator, wrap result in double quotes for CSV compatibility
            if [[ $separator == "," ]]; then
                echo "\"$result\""
            else
                echo "$result"
            fi
        fi
    else
        log "DEBUG" "jq array query failed: $jq_query"
        echo "$default_value"
    fi
}

#######################################
# extract_jq_value: Extract value using jq
#
# Description:
#   Extracts a single value from JSON using jq with default value support
#
# Globals:
#   None
#
# Arguments:
#   $1 - JSON data
#   $2 - jq query
#   $3 - default value (optional, defaults to "N/A")
#
# Outputs:
#   Extracted value or default to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   result=$(extract_jq_value "$json" ".name")
#
#######################################
function extract_jq_value {
    local json_data="$1"
    local jq_query="$2"
    local default_value="${3:-N/A}"

    # Handle empty JSON data
    if [[ -z $json_data || $json_data == "null" ]]; then
        echo "$default_value"
        return 0
    fi

    # Execute jq query and handle errors
    local result
    if result=$(echo "$json_data" | jq -r "$jq_query" 2> /dev/null); then
        # Handle null or empty results
        if [[ -z $result || $result == "null" ]]; then
            echo "$default_value"
        else
            echo "$result"
        fi
    else
        log "DEBUG" "jq query failed: $jq_query"
        echo "$default_value"
    fi
}

#######################################
# format_aws_timestamp: Convert Unix timestamp to readable date
#
# Description:
#   Converts Unix timestamp (seconds or milliseconds) to human-readable date format
#
# Globals:
#   None
#
# Arguments:
#   $1 - Unix timestamp (seconds or milliseconds)
#
# Outputs:
#   Formatted date string (YYYY-MM-DD HH:MM:SS) or "N/A" to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   date=$(format_aws_timestamp 1640995200)
#
#######################################
function format_aws_timestamp {
    local timestamp="$1"

    # Handle empty or non-numeric input
    if [[ ! $timestamp =~ ^[0-9]+$ ]]; then
        echo "N/A"
        return 0
    fi

    # Convert milliseconds to seconds if needed
    if [[ ${#timestamp} -gt 10 ]]; then
        timestamp=$((timestamp / 1000))
    fi

    # Format timestamp
    if date -d "@$timestamp" '+%Y-%m-%d %H:%M:%S' 2> /dev/null; then
        return 0
    else
        echo "N/A"
        return 1
    fi
}

#######################################
# get_aws_account_id: Get AWS account ID
#
# Description:
#   Retrieves the current AWS account ID from caller identity
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   AWS account ID (to stdout) or exits on error
#
# Returns:
#   0 on success
#
# Usage:
#   account_id=$(get_aws_account_id)
#
#######################################
function get_aws_account_id {
    local account_id
    if ! account_id=$(aws sts get-caller-identity --query Account --output text 2> /dev/null); then
        log "ERROR" "Failed to get AWS account ID. Check AWS credentials."
        return 1
    fi
    echo "$account_id"
    return 0
}

#######################################
# get_aws_region: Get current AWS region
#
# Description:
#   Determines the current AWS region from configuration or instance metadata
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Current AWS region (to stdout) or exits on error
#
# Returns:
#   0 on success
#
# Usage:
#   region=$(get_aws_region)
#
#######################################
function get_aws_region {
    local region
    local region_from_aws
    # Environment variables take precedence over the AWS config file (same as the AWS CLI)
    if [[ -n ${AWS_REGION:-} ]]; then
        echo "$AWS_REGION"
        return 0
    fi
    if [[ -n ${AWS_DEFAULT_REGION:-} ]]; then
        echo "$AWS_DEFAULT_REGION"
        return 0
    fi

    # aws configure get region returns empty string (exit 0) when not set, so capture value and test
    region_from_aws=$(aws configure get region 2> /dev/null || true)
    if [[ -n $region_from_aws ]]; then
        echo "$region_from_aws"
        return 0
    fi

    # Try to get from instance metadata if running on EC2 (IMDSv2). Off EC2 this fails fast.
    local imds_token
    local region_from_meta=""
    imds_token=$(curl -s --connect-timeout 1 --max-time 2 -X PUT -H "X-aws-ec2-metadata-token-ttl-seconds: 60" http://169.254.169.254/latest/api/token 2> /dev/null || true)
    if [[ -n $imds_token ]]; then
        region_from_meta=$(curl -s --connect-timeout 1 --max-time 2 -H "X-aws-ec2-metadata-token: ${imds_token}" http://169.254.169.254/latest/meta-data/placement/region 2> /dev/null || true)
    fi
    if [[ -n $region_from_meta ]]; then
        echo "$region_from_meta"
        return 0
    fi

    error_exit "Failed to determine AWS region. Set AWS_DEFAULT_REGION or configure AWS CLI."
}

#######################################
# get_kms_name: Resolve KMS Key ARN/ID to alias/name
#
# Description:
#   Resolves a KMS Key ARN or Key ID to a human-friendly alias/name
#
# Globals:
#   None
#
# Arguments:
#   $1 - KMS Key ARN or Key ID
#   $2 - AWS region (optional, defaults to current region)
#
# Outputs:
#   KMS alias/name or original input to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   name=$(get_kms_name "arn:aws:kms:us-east-1:123456789012:key/12345678-1234-1234-1234-123456789012")
#
#######################################
function get_kms_name {
    local kms_identifier="$1"
    local region="${2:-}"
    if [[ -z $region ]]; then
        # Assign separately: inside "local x=$(...)" a failure (and error_exit) is masked
        region=$(get_aws_region) || return 1
    fi

    if [[ -z $kms_identifier || $kms_identifier == "N/A" ]]; then
        echo "N/A"
        return 1
    fi

    # If this is an alias ARN (arn:aws:kms:...:alias/...), just return the alias part
    if [[ $kms_identifier == *":alias/"* ]]; then
        echo "${kms_identifier##*:}"
        return 0
    fi

    # If this is a key ARN (arn:aws:kms:...:key/<id>), extract the key id
    local key_id="$kms_identifier"
    if [[ $kms_identifier == arn:aws:kms:*:*:key/* ]]; then
        key_id="${kms_identifier##*/}"
    fi

    # Try to describe the key to verify it exists (and obtain the canonical KeyId)
    local key_meta
    key_meta=$(aws_safe_exec aws kms describe-key --key-id "$key_id" --region "$region" --output json 2> /dev/null || echo '{}')
    if [[ $key_meta != "{}" ]]; then
        key_id=$(echo "$key_meta" | jq -r '.KeyMetadata.KeyId' 2> /dev/null || echo "$key_id")
    fi

    # Try to find an alias for the key
    local aliases_out alias_name
    # Use aws_paginate_items to reliably handle pagination and transient errors
    aliases_out=$(aws_paginate_items 'Aliases' aws kms list-aliases --key-id "$key_id" --region "$region" 2> /dev/null | jq -s '{Aliases: .}' 2> /dev/null) || aliases_out='{}'
    alias_name=$(echo "$aliases_out" | jq -r '.Aliases[]?.AliasName' 2> /dev/null | head -n1 || true)
    if [[ -n $alias_name && $alias_name != "null" ]]; then
        echo "$alias_name"
        return 0
    fi

    # As a last resort, return the KeyId or the original identifier
    if [[ -n $key_id ]]; then
        echo "$key_id"
        return 0
    fi

    echo "$kms_identifier"
    return 1
}

#######################################
# get_resource_name_from_arn: Get resource name from ARN
#
# Description:
#   Extracts the resource name from an AWS ARN
#
# Globals:
#   None
#
# Arguments:
#   $1 - AWS ARN
#
# Outputs:
#   Resource name (to stdout) or exits on error
#
# Returns:
#   0 on success
#
# Usage:
#   name=$(get_resource_name_from_arn "arn:aws:s3:::my-bucket")
#
#######################################
function get_resource_name_from_arn {
    local arn="$1"
    local arn_json
    local resource_part

    # Capture parse_arn first: in "parse_arn | jq" only jq's status would be tested
    if ! arn_json=$(parse_arn "$arn"); then
        return 1
    fi
    resource_part=$(jq -r '.resource' <<< "$arn_json")

    # Handle different resource formats; whichever separator comes first decides
    if [[ $resource_part == */* && ${resource_part%%/*} != *:* ]]; then
        # Format: resource-type/resource-name
        echo "${resource_part##*/}"
    elif [[ $resource_part == *:* ]]; then
        # Format: resource-type:resource-name[:qualifier] (qualifier such as a Lambda alias or "*" is dropped)
        local name_part="${resource_part#*:}"
        echo "${name_part%%:*}"
    else
        # Simple resource name
        echo "$resource_part"
    fi
}

#######################################
# get_security_group_name: Resolve Security Group ID to name
#
# Description:
#   Resolves a Security Group ID to a human-friendly name using tags
#
# Globals:
#   None
#
# Arguments:
#   $1 - Security Group ID
#   $2 - AWS region (optional, defaults to current region)
#
# Outputs:
#   Security Group name or original ID to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   name=$(get_security_group_name "sg-0123456789abcdef0")
#
#######################################
function get_security_group_name {
    resolve_ec2_tagged_resource_name "$1" "${2:-}" '^sg-[0-9a-fA-F]+$' describe-security-groups --group-ids SecurityGroups GroupName
}

#######################################
# get_subnet_name: Resolve Subnet ID to name
#
# Description:
#   Resolves a Subnet ID to a human-friendly name using tags
#
# Globals:
#   None
#
# Arguments:
#   $1 - Subnet ID
#   $2 - AWS region (optional, defaults to current region)
#
# Outputs:
#   Subnet name or original ID to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   name=$(get_subnet_name "subnet-0123456789abcdef0")
#
#######################################
function get_subnet_name {
    resolve_ec2_tagged_resource_name "$1" "${2:-}" '^subnet-[0-9a-fA-F]+$' describe-subnets --subnet-ids Subnets SubnetId
}

#######################################
# get_vpc_name: Resolve VPC ID to name
#
# Description:
#   Resolves a VPC ID to a human-friendly name using tags
#
# Globals:
#   None
#
# Arguments:
#   $1 - VPC ID
#   $2 - AWS region (optional, defaults to current region)
#
# Outputs:
#   VPC name or original ID to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   name=$(get_vpc_name "vpc-0123456789abcdef0")
#
#######################################
function get_vpc_name {
    resolve_ec2_tagged_resource_name "$1" "${2:-}" '^vpc-[0-9a-fA-F]+$' describe-vpcs --vpc-ids Vpcs VpcId
}

#######################################
# get_waf_association: Get WAF association for a resource
#
# Description:
#   Retrieves the WAF Web ACL ARN associated with a resource
#
# Globals:
#   None
#
# Arguments:
#   $1 - Resource ARN
#   $2 - AWS region
#
# Outputs:
#   WAF Web ACL ARN or "N/A" to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   waf_arn=$(get_waf_association "arn:aws:cloudfront::123456789012:distribution/ABC123" "us-east-1")
#
#######################################
function get_waf_association {
    local resource_arn="$1"
    local region="$2"

    # Try WAFv2 first, then WAF Classic
    local waf_result
    waf_result=$(aws wafv2 get-web-acl-for-resource --resource-arn "$resource_arn" --region "$region" 2> /dev/null || echo '{}')

    extract_jq_value "$waf_result" '.WebACL.ARN'
}

#######################################
# get_waf_name: Resolve WAF WebACL ARN to name
#
# Description:
#   Resolves a WAFv2 WebACL ARN to its human-friendly Name
#
# Globals:
#   None
#
# Arguments:
#   $1 - WAF WebACL ARN
#   $2 - AWS region (optional, defaults to current region)
#
# Outputs:
#   WebACL Name or ARN to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   name=$(get_waf_name "arn:aws:wafv2:us-east-1:123456789012:regional/webacl/MyWebACL/uuid")
#
#######################################
function get_waf_name {
    local waf_arn="$1"
    local region="${2:-}"
    if [[ -z $region ]]; then
        # Assign separately: inside "local x=$(...)" a failure (and error_exit) is masked
        region=$(get_aws_region) || return 1
    fi

    if [[ -z $waf_arn || $waf_arn == "N/A" ]]; then
        echo "N/A"
        return 1
    fi

    # Try to extract the name directly from ARN: /webacl/<name>/...
    local waf_name
    waf_name=$(echo "$waf_arn" | sed -n 's#.*/webacl/\([^/]*\)/.*#\1#p' || true)
    if [[ -n $waf_name ]]; then
        echo "$waf_name"
        return 0
    fi

    # Fallback: query list-web-acls for REGIONAL and CLOUDFRONT scopes and match ARN
    for scope in REGIONAL CLOUDFRONT; do
        local out
        # WAF CLOUDFRONT scope is global and should be queried in us-east-1 for reliability
        local list_region
        if [[ $scope == "CLOUDFRONT" ]]; then
            list_region="us-east-1"
        else
            list_region="$region"
        fi

        out=$(aws wafv2 list-web-acls --scope "$scope" --region "$list_region" --output json 2> /dev/null || echo '{}')
        waf_name=$(echo "$out" | jq -r --arg arn "$waf_arn" '.WebACLs[]? | select(.ARN==$arn) | .Name' 2> /dev/null || true)
        if [[ -n $waf_name && $waf_name != "null" ]]; then
            echo "$waf_name"
            return 0
        fi
    done

    # As a last resort, return the ARN so callers have something to show
    echo "$waf_arn"
    return 1
}

#######################################
# is_service_available_in_region: Check if AWS service is available in region
#
# Description:
#   Checks if a specific AWS service is available in the given region
#
# Globals:
#   None
#
# Arguments:
#   $1 - AWS service name
#   $2 - AWS region (optional, defaults to current region)
#
# Outputs:
#   None
#
# Returns:
#   0 if service is available, 1 if not
#
# Usage:
#   if is_service_available_in_region "lambda" "us-west-2"; then echo "Available"; fi
#
#######################################
function is_service_available_in_region {
    local service="$1"

    # Some services are global: no region needed
    case "$service" in
        iam | cloudfront | route53 | waf)
            return 0
            ;;
    esac

    local region="${2:-}"
    if [[ -z $region ]]; then
        # Assign separately: inside "local x=$(...)" a failure (and error_exit) is masked
        region=$(get_aws_region) || return 1
    fi

    # Check if service is available in region by attempting to list resources
    case "$service" in
        ec2)
            # Check that the region exists in the aws ec2 describe-regions output
            if aws ec2 describe-regions --output json 2> /dev/null | jq -r '.Regions[].RegionName' 2> /dev/null | grep -qx "$region"; then
                return 0
            else
                return 1
            fi
            ;;
        s3)
            # S3 is global but we can attempt a head-bucket call is not appropriate here; assume S3 generally available
            return 0
            ;;
        lambda)
            # Try a lightweight call to list-functions in the target region
            if aws lambda list-functions --region "$region" --max-items 1 > /dev/null 2>&1; then
                return 0
            else
                return 1
            fi
            ;;
        *)
            # Generic check - try to call a basic list operation
            log "DEBUG" "Service availability check not implemented for: $service"
            return 0
            ;;
    esac
}

#######################################
# parse_arn: Parse ARN components
#
# Description:
#   Parses an AWS ARN into its component parts
#
# Globals:
#   None
#
# Arguments:
#   $1 - AWS ARN
#
# Outputs:
#   JSON object with ARN components (to stdout) or exits on error
#
# Returns:
#   0 on success
#
# Usage:
#   components=$(parse_arn "arn:aws:s3:::my-bucket")
#
#######################################
function parse_arn {
    local arn="$1"

    # Validate ARN format
    if [[ ! $arn =~ ^arn:aws[^:]*:[^:]*:[^:]*:[^:]*:.+ ]]; then
        log "ERROR" "Invalid ARN format: $arn"
        return 1
    fi

    # Split the first five fields; the resource is everything after the fifth colon
    # (it may itself contain colons, e.g. arn:aws:lambda:r:acct:function:name)
    local -a arn_parts
    IFS=':' read -ra arn_parts <<< "$arn"
    local resource="${arn#*:*:*:*:*:}"

    # Create JSON object
    jq -n \
        --arg partition "${arn_parts[1]}" \
        --arg service "${arn_parts[2]}" \
        --arg region "${arn_parts[3]}" \
        --arg account "${arn_parts[4]}" \
        --arg resource "$resource" \
        '{
            partition: $partition,
            service: $service,
            region: $region,
            account: $account,
            resource: $resource
        }'
}

#######################################
# resolve_ec2_tagged_resource_name: Resolve EC2 resource ID to display name
#
# Description:
#   Shared helper for Security Group, Subnet, and VPC name resolution.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Resource ID
#   $2 - AWS region (optional, defaults to current region)
#   $3 - ID regex pattern (e.g. ^sg-[0-9a-fA-F]+$)
#   $4 - AWS EC2 describe subcommand (e.g. describe-security-groups)
#   $5 - AWS ID flag (e.g. --group-ids)
#   $6 - jq collection key (e.g. SecurityGroups)
#   $7 - jq fallback field when Name tag is absent (e.g. GroupName)
#
# Outputs:
#   Resource name or original ID to stdout
#
# Returns:
#   0 on success, 1 when AWS call fails or ID is empty
#
#######################################
function resolve_ec2_tagged_resource_name {
    local resource_id="$1"
    local region="${2:-}"
    if [[ -z $region ]]; then
        # Assign separately: inside "local x=$(...)" a failure (and error_exit) is masked
        region=$(get_aws_region) || return 1
    fi
    local id_pattern="$3"
    local describe_subcommand="$4"
    local id_flag="$5"
    local jq_collection="$6"
    local jq_fallback_field="$7"

    if [[ -z $resource_id ]]; then
        echo "N/A"
        return 1
    fi

    if [[ ! $resource_id =~ $id_pattern ]]; then
        echo "$resource_id"
        return 0
    fi

    local cmd out resource_name jq_program
    cmd=(aws ec2 "${describe_subcommand}" "${id_flag}" "$resource_id" --region "$region" --output json)
    if out=$(aws_safe_exec "${cmd[@]}" 2> /dev/null); then
        jq_program=$(printf '.%s[0] | (.Tags[]? | select(.Key|ascii_downcase=="name") | .Value) // .%s // ""' \
            "$jq_collection" "$jq_fallback_field")
        resource_name=$(echo "$out" | jq -r "${jq_program}" 2> /dev/null || true)
        if [[ -n $resource_name ]]; then
            echo "$resource_name"
            return 0
        fi
        echo "$resource_id"
        return 0
    fi

    echo "$resource_id"
    return 1
}

#######################################
# set_task_log_retention: Set the retention of an ECS task log group
#
# Description:
#   The awslogs driver creates log groups that never expire. When the rendered
#   task config has log_retention_days, creates the log group if it does not
#   exist and sets that retention. Does nothing without log_retention_days.
#
# Globals:
#   AWS_REGION - Read by the AWS CLI
#
# Arguments:
#   $1 - Rendered task config JSON (log_retention_days and
#        task.container_definitions.log_configuration.options.log_group)
#
# Outputs:
#   Writes progress to stdout and AWS CLI errors to stderr
#
# Returns:
#   0 on success or nothing to do, non-zero if the config or CloudWatch Logs fails
#
# Usage:
#   set_task_log_retention "$config_json"
#
#######################################
function set_task_log_retention {
    local config="$1" days group output
    days=$(jq -r '.log_retention_days // empty' <<< "$config") || return 1
    group=$(jq -r '.task.container_definitions.log_configuration.options.log_group // empty' <<< "$config") || return 1
    [[ -n $days && -n $group ]] || return 0

    if ! output=$(aws logs create-log-group --log-group-name "$group" 2>&1) \
        && [[ $output != *ResourceAlreadyExistsException* ]]; then
        echo "$output" >&2
        return 1
    fi
    aws logs put-retention-policy --log-group-name "$group" --retention-in-days "$days" || return 1
    log "INFO" "Log retention: ${group} = ${days} days"
}

#######################################
# validate_aws_config: Validate AWS CLI configuration
#
# Description:
#   Validates that AWS CLI is properly configured and accessible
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
#   None (exits on validation failure)
#
# Usage:
#   validate_aws_config
#
#######################################
function validate_aws_config {
    require_dependencies "aws" "jq"

    # Test AWS CLI access
    if ! aws sts get-caller-identity > /dev/null 2>&1; then
        error_exit "AWS CLI is not properly configured. Run 'aws configure' or set AWS credentials."
    fi

    log "INFO" "AWS CLI configuration validated"
}
