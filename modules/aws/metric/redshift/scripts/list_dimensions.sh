#!/bin/bash
#######################################
# Description: List extra CloudWatch dimension sets of Redshift metrics as a JSON object
#
# Usage: ./list_dimensions.sh [region]
#   region: (Optional) AWS region
#
# Output:
# - JSON object with "result" key (a JSON string)
# - The JSON string maps threshold metric key -> cluster identifier -> list of dimension maps
#   ex) {"wlm_queue_length":{"c1":[{"QueueName":"Default queue"}]}}
# - Used by Terraform external data source
#
# Discovery Rules:
# - Source is aws cloudwatch list-metrics (only metrics that published data in roughly the last two weeks)
# - Only metrics that have a ClusterIdentifier dimension are kept, and ClusterIdentifier is dropped from each set
# - Dimension sets that contain NodeID are excluded (to avoid per-node alarms)
# - wlm_* metrics keep only sets whose only extra dimension is QueueName
# - query_duration keeps only latency = short (medium/long always exceed the default threshold)
# - Duplicated sets are removed
#
# Design Rules:
# - Must output valid JSON for Terraform external data source consumption
# - All values in output must be strings
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

#######################################
# show_usage: Display script usage information
#
# Description:
#   Displays usage information for the script, including options and examples
#
# Arguments:
#   None
#
# Returns:
#   None (outputs to stdout)
#
# Usage:
#   show_usage
#
#######################################
function show_usage {
    cat << USAGE
Usage: $(basename "$0") [region]

Description: List extra CloudWatch dimension sets of Redshift metrics as a JSON object.

Arguments:
  region        (Optional) AWS region

Options:
  -h, --help    Display this help message

Example: $(basename "$0")
Example: $(basename "$0") us-east-1
USAGE
    exit 0
}

#######################################
# main: Main execution function
#
# Description:
#   Main execution function
#
# Arguments:
#   $@ - Command line arguments
#
# Global Variables:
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
    local region="${1:-}" # Optional region parameter

    # Parse arguments
    case "$region" in
        -h | --help)
            show_usage
            ;;
    esac

    # Validate dependencies
    if ! command -v aws > /dev/null 2>&1; then
        echo "ERROR: aws CLI is required" >&2
        exit 1
    fi

    if ! command -v jq > /dev/null 2>&1; then
        echo "ERROR: jq is required" >&2
        exit 1
    fi

    # CloudWatch metric name and threshold metric key pairs that need extra dimensions
    local -a metrics=(
        "PercentageQuotaUsed:percentage_quota_used"
        "QueriesCompletedPerSecond:queries_completed_per_second"
        "QueryDuration:query_duration"
        "QueryRuntimeBreakdown:query_runtime_breakdown"
        "SchemaQuota:schema_quota"
        "StorageUsed:storage_used"
        "WLMQueriesCompletedPerSecond:wlm_queries_completed_per_second"
        "WLMQueryDuration:wlm_query_duration"
        "WLMQueueLength:wlm_queue_length"
        "WLMQueueWaitTime:wlm_queue_wait_time"
        "WLMRunningQueries:wlm_running_queries"
    )

    # Collect the dimension sets of each metric as {key: {cluster: [sets]}}
    local -a parts=()
    local entry metric_name key response
    for entry in "${metrics[@]}"; do
        metric_name="${entry%%:*}"
        key="${entry#*:}"

        local -a aws_cmd=(aws cloudwatch list-metrics --namespace AWS/Redshift --metric-name "$metric_name" --output json)
        if [[ -n $region ]]; then
            aws_cmd+=(--region "$region")
        fi

        response=$("${aws_cmd[@]}")
        parts+=("$(echo "$response" | jq -c --arg key "$key" '
            [
              .Metrics[]
              | (.Dimensions | map({(.Name): .Value}) | add // {})
              | select(has("ClusterIdentifier") and (has("NodeID") | not))
              | select(($key | startswith("wlm_") | not) or ((keys - ["ClusterIdentifier"]) == ["QueueName"]))
              | select(($key != "query_duration") or (.latency == "short"))
            ]
            | group_by(.ClusterIdentifier)
            | map({
                key: .[0].ClusterIdentifier,
                value: (map(del(.ClusterIdentifier)) | map(select(length > 0)) | unique)
              })
            | map(select(.value | length > 0))
            | from_entries
            | if length > 0 then {($key): .} else {} end
        ')")
    done

    # Merge all metrics into one object
    local merged
    merged=$(printf '%s\n' "${parts[@]}" | jq -sc 'add // {}')

    # Output as JSON - all values must be strings for Terraform external data source
    jq -n --arg r "$merged" '{result: $r}'
}

# Only call main if script is executed directly
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
