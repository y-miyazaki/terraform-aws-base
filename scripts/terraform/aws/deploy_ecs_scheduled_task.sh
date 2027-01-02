#!/bin/bash
#######################################
# Description: Deploy ECS scheduled task (task definition + EventBridge rules)
#
# Usage: ./deploy_ecs_scheduled_task.sh [options] [action]
#   actions:
#     apply  Register task definition and apply EventBridge rules (default)
#     diff   Show diff between local config and remote state
#     run    Manually trigger a specific EventBridge rule
#   options:
#     -h, --help             Display this help message
#     -e, --env ENV          Target environment: dev,stg,prd (default: dev)
#     -n, --rule-name NAME   EventBridge rule name to trigger (required for run action)
#     -p, --path PATH        Path to ECS scheduled task directory (required)
#     -r, --region REGION    AWS region (default: auto-detected via aws configure get region)
#
# Design Rules:
#   - Rule 1: Render Jsonnet to JSON first (ecschedule does not support --ext-str)
#   - Rule 2: Clean up temp files on exit via trap
#   - Rule 3: Check diffs before deploying; skip if no changes to avoid unnecessary
#             task definition revisions and EventBridge rule updates
#   - Rule 4: ecspresso diff error (e.g., task def not yet registered) is treated as
#             "has changes" to handle first deploys safely
#   - Rule 5: Script-level diff checking limits to ECS configs/templates only.
#             For script deployment tracking across multiple services/tasks, use
#             CI/CD workflow which detects scripts/ changes via git diff
#   - Rule 6: Removed EventBridge rules are deleted (-prune) only when the ecschedule config
#             sets a trackingId. Set one that is unique per task directory
#
# Output:
# - Task definition registration and EventBridge rule status to stdout
# - Exit code 0 on success, non-zero on failure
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
ACTION="apply"
ACCOUNT_ID=""
AWS_REGION="${AWS_REGION:-}"
SCHEDULED_TASK_NAME=""
ENV="dev"
RULE_NAME=""
TASK_PATH=""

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
Description: Deploy ECS scheduled task (task definition + EventBridge rules)

Actions:
  apply  Register task definition and apply EventBridge rules (default)
  diff   Show diff between local config and remote state
  run    Manually trigger a specific EventBridge rule

Options:
  -h, --help             Display this help message
  -e, --env ENV          Target environment: dev,stg,prd (default: dev)
  -n, --rule-name NAME   EventBridge rule name to trigger (required for run action)
  -p, --path PATH        Path to ECS scheduled task directory (required)
  -r, --region REGION    AWS region (default: auto-detected via aws configure)

Examples:
  $(basename "$0") -p ecs/ecs-scheduled-task/test-batch
  $(basename "$0") -p ecs/ecs-scheduled-task/test-batch -e prd apply
  $(basename "$0") --path ecs/ecs-scheduled-task/test-batch --env dev diff
  $(basename "$0") -p ecs/ecs-scheduled-task/test-batch -e dev run -n dev-test-batch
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
#   ACTION     - Set to the provided action (apply, diff, run)
#   AWS_REGION - Set to the provided AWS region
#   ENV        - Set to the provided target environment
#   RULE_NAME  - Set to the EventBridge rule name (for run action)
#   TASK_PATH  - Set to the provided ECS scheduled task directory path
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on failure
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
            -n | --rule-name)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                RULE_NAME="$2"
                shift 2
                ;;
            -p | --path)
                [[ $# -ge 2 ]] || error_exit "Option $1 requires a value"
                TASK_PATH="$2"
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
            apply | diff | run)
                ACTION="$1"
                shift
                ;;
            *)
                error_exit "Unexpected argument: $1"
                ;;
        esac
    done

    # Validate required arguments
    if [[ -z ${TASK_PATH} ]]; then
        echo "Error: --path is required" >&2
        show_usage 1
    fi

    if [[ $ACTION == "run" && -z ${RULE_NAME} ]]; then
        echo "Error: --rule-name is required for the run action" >&2
        show_usage 1
    fi
}

#######################################
# apply_scheduled_task: Register task definition and apply EventBridge rules
#
# Description:
#   Step 1: Checks diffs to determine what has changed
#   Step 2: Registers task definition via ecspresso if task definition changed
#   Step 3: Applies EventBridge rules via ecschedule if rules changed
#   Skips deploy entirely if neither has changed (prevents unnecessary revisions)
#
# Globals:
#   ACCOUNT_ID - AWS account ID
#   AWS_REGION - AWS region
#   ENV        - Target environment name
#
# Arguments:
#   $1 - Path to the rendered ecschedule JSON config (temp file)
#
# Outputs:
#   None
#
# Returns:
#   Exits with status 0 if no changes detected, non-zero on failure
#
# Usage:
#   apply_scheduled_task "$tmp_config"
#
#######################################
function apply_scheduled_task {
    local tmp_config="$1"
    local prune
    prune=$(get_prune_option "$tmp_config")

    # Projects without the shared entry template keep their log groups as they are
    local entry="../../templates/scheduled-task-config.entry.jsonnet"
    if [[ -f $entry ]]; then
        local task_config
        task_config=$(jsonnet \
            -V ENV="$ENV" \
            -V NAME="$SCHEDULED_TASK_NAME" \
            -V ACCOUNT_ID="$ACCOUNT_ID" \
            -V AWS_REGION="$AWS_REGION" \
            "$entry")
        set_task_log_retention "$task_config"
    fi

    # Task definition diff: empty stdout = no changes
    local td_changed=false td_diff actual_td_diff
    if td_diff=$(ecspresso diff \
        --config ecspresso.jsonnet \
        --ext-str ENV="$ENV" \
        --ext-str NAME="$SCHEDULED_TASK_NAME" \
        --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
        --ext-str AWS_REGION="$AWS_REGION" 2>&1); then
        # Filter out log messages to get actual diff content
        actual_td_diff=$(echo "$td_diff" | grep -v "^\[" | grep -v "^20[0-9][0-9]" | grep -v "^\s*$" || true)
        if [[ -n $actual_td_diff ]]; then
            td_changed=true
            echo "$actual_td_diff"
        else
            log "INFO" "Task definition: no changes"
        fi
    else
        td_changed=true
        log "INFO" "Task definition: cannot compare (may be first deploy), will register"
    fi

    # EventBridge rules diff: use unified diff format for reliable change detection
    # NOTE: ecschedule diff -u produces git-style unified diff output
    # Empty output = no changes; non-empty output = changes detected
    # Filter out log messages to get actual diff content
    local schedule_changed=false schedule_diff actual_schedule_diff
    if schedule_diff=$(ecschedule -conf "$tmp_config" diff -all ${prune:+"$prune"} -u 2>&1); then
        actual_schedule_diff=$(echo "$schedule_diff" | grep -v "^\[" | grep -v "^20[0-9][0-9]" | grep -v "^\s*$" || true)
        if [[ -n $actual_schedule_diff ]]; then
            schedule_changed=true
            echo "$actual_schedule_diff"
        else
            log "INFO" "EventBridge rules: no changes"
        fi
    else
        schedule_changed=true
        log "INFO" "EventBridge rules: diff failed, will apply"
    fi

    if [[ $td_changed == "false" && $schedule_changed == "false" ]]; then
        log "INFO" "No changes detected, skipping deploy"
        return 0
    fi

    # Step 2: Register task definition via ecspresso if changed
    # ecschedule apply requires the task definition to already exist in ECS
    if [[ $td_changed == "true" ]]; then
        echo_section "Registering task definition (ecspresso register)"
        ecspresso register \
            --config ecspresso.jsonnet \
            --ext-str ENV="$ENV" \
            --ext-str NAME="$SCHEDULED_TASK_NAME" \
            --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
            --ext-str AWS_REGION="$AWS_REGION"
        log "INFO" "Task definition registered"
    fi

    # Step 3: Apply EventBridge rules via ecschedule if changed
    if [[ $schedule_changed == "true" ]]; then
        echo_section "Applying EventBridge rules (ecschedule apply)"
        ecschedule -conf "$tmp_config" apply -all ${prune:+"$prune"}
        log "INFO" "Apply completed"
    fi
}

#######################################
# diff_scheduled_task: Show diff between local config and remote state
#
# Description:
#   Displays the task definition diff via ecspresso and EventBridge rules diff
#   via ecschedule for the specified environment
#
# Globals:
#   ACCOUNT_ID - AWS account ID
#   AWS_REGION - AWS region
#   ENV        - Target environment name
#
# Arguments:
#   $1 - Path to the rendered ecschedule JSON config (temp file)
#
# Outputs:
#   None
#
# Returns:
#   Exits with non-zero status on failure
#
# Usage:
#   diff_scheduled_task "$tmp_config"
#
#######################################
function diff_scheduled_task {
    local tmp_config="$1"
    local prune
    prune=$(get_prune_option "$tmp_config")

    echo_section "Task definition diff (ecspresso)"
    ecspresso diff \
        --config ecspresso.jsonnet \
        --ext-str ENV="$ENV" \
        --ext-str NAME="$SCHEDULED_TASK_NAME" \
        --ext-str ACCOUNT_ID="$ACCOUNT_ID" \
        --ext-str AWS_REGION="$AWS_REGION" \
        || log "INFO" "(task definition not yet registered)"

    echo_section "EventBridge rules diff (ecschedule)"
    ecschedule -conf "$tmp_config" diff -all ${prune:+"$prune"}

    log "INFO" "Diff completed"
}

#######################################
# get_prune_option: Decide whether ecschedule may delete rules missing from the config
#
# Description:
#   Without a trackingId, ecschedule falls back to the cluster name, so -prune would also
#   delete the rules of every other task directory on the same cluster
#
# Globals:
#   SCHEDULED_TASK_NAME - Scheduled task name shown in the warning
#
# Arguments:
#   $1 - Path to the rendered ecschedule JSON config (temp file)
#
# Outputs:
#   STDOUT: -prune when the config sets a trackingId, otherwise nothing
#   STDERR: a warning when the config has no trackingId
#
# Returns:
#   0 on success, non-zero when the config is not valid JSON
#
# Usage:
#   prune=$(get_prune_option "$tmp_config")
#
#######################################
function get_prune_option {
    local tracking_id
    tracking_id=$(jq -r '.trackingId // empty' "$1") || return 1
    if [[ -n $tracking_id ]]; then
        echo "-prune"
    else
        log "WARN" "${SCHEDULED_TASK_NAME}: the ecschedule config has no trackingId, so removed rules are not detected or deleted. Set a trackingId that is unique per directory."
    fi
}

#######################################
# run_scheduled_task: Manually trigger a specific EventBridge rule
#
# Description:
#   Triggers a specific EventBridge rule immediately via ecschedule run
#
# Globals:
#   RULE_NAME - EventBridge rule name to trigger
#
# Arguments:
#   $1 - Path to the rendered ecschedule JSON config (temp file)
#
# Outputs:
#   None
#
# Returns:
#   Exits with non-zero status on failure
#
# Usage:
#   run_scheduled_task "$tmp_config"
#
#######################################
function run_scheduled_task {
    local tmp_config="$1"

    ecschedule -conf "$tmp_config" run -rule "$RULE_NAME"
    log "INFO" "Run completed: ${RULE_NAME}"
}

#######################################
# main: Main process
#
# Description:
#   Main function to execute the ECS scheduled task deployment workflow.
#   Renders Jsonnet config to a temporary JSON file for ecschedule,
#   then delegates to the appropriate action function.
#
# Globals:
#   ACTION     - Action to perform (apply, diff, run)
#   ACCOUNT_ID - AWS account ID
#   AWS_REGION - AWS region
#   ENV        - Target environment name
#   RULE_NAME  - EventBridge rule name (for run action)
#   TASK_PATH  - Path to ECS scheduled task directory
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
    require_dependencies "aws" "ecschedule" "ecspresso" "jq" "jsonnet"

    # Check AWS credentials before any AWS CLI usage
    check_aws_credentials || error_exit "AWS credentials are not set or invalid."

    # Auto-detect ACCOUNT_ID and AWS_REGION from AWS CLI
    ACCOUNT_ID=$(get_aws_account_id) || error_exit "Failed to get AWS account ID"
    AWS_REGION="${AWS_REGION:-$(get_aws_region)}"
    # Child tools (sam, ecspresso, ecschedule) read the region from the environment
    export AWS_REGION

    # Resolve task path to absolute path
    local abs_path
    abs_path="$(cd "${TASK_PATH}" 2> /dev/null && pwd)" \
        || error_exit "Task path does not exist: ${TASK_PATH}"

    echo_section "${ACTION}: ECS scheduled task in ${abs_path} -> ${ENV}"
    log "INFO" "Account ID: ${ACCOUNT_ID}"
    log "INFO" "Region: ${AWS_REGION}"

    # Change to task directory so ecspresso and ecschedule can find their config files
    cd "${abs_path}"

    # Resolve scheduled task name from directory name (matches registry.jsonnet key)
    SCHEDULED_TASK_NAME=$(basename "${abs_path}")
    log "INFO" "Scheduled task name: ${SCHEDULED_TASK_NAME}"

    # Render Jsonnet to a temporary JSON file
    # ecschedule does not support --ext-str; rendering is handled here by the jsonnet CLI
    # ecspresso supports --ext-str natively, so no pre-rendering is needed for task definitions
    # A temp dir keeps the .json file name portable (a suffix after the X's is GNU-only in mktemp)
    local tmp_dir tmp_config
    tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/ecschedule-XXXXXX")
    tmp_config="${tmp_dir}/ecschedule.json"
    # Expand now: tmp_dir is local to main and is out of scope when the EXIT trap fires
    # shellcheck disable=SC2064
    trap "rm -rf '${tmp_dir}'" EXIT

    echo_section "Rendering configs: ENV=${ENV}"
    jsonnet \
        -V ENV="$ENV" \
        -V NAME="$SCHEDULED_TASK_NAME" \
        -V ACCOUNT_ID="$ACCOUNT_ID" \
        -V AWS_REGION="$AWS_REGION" \
        ecschedule.jsonnet > "${tmp_config}"

    case "$ACTION" in
        apply)
            apply_scheduled_task "$tmp_config"
            ;;
        diff)
            diff_scheduled_task "$tmp_config"
            ;;
        run)
            run_scheduled_task "$tmp_config"
            ;;
        *)
            error_exit "Unknown action: ${ACTION}. Use: apply, diff, run"
            ;;
    esac

    echo_section "Process completed successfully"
}

# Only call main function if script is executed directly, not sourced
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
