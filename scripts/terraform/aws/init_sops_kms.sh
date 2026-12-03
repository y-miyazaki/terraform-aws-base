#!/bin/bash
#######################################
# Description:
#   Creates (or converges) the customer managed KMS key that encrypts the SOPS files
#   under terraform/application/sops. The key lives outside the Terraform stack on purpose: the
#   stack decrypts the SOPS files at plan time, so a key created by the same stack
#   cannot exist before the first plan, and destroying the stack would make the
#   encrypted files unreadable.
#
# Usage:
#   bash init_sops_kms.sh --alias <alias> [OPTIONS]
#
#   options:
#     --alias <name>            Key alias, with or without the "alias/" prefix (required)
#     --admin-role-arn <arn>    Role that manages the key, without use of it (repeatable, optional)
#     --editor-role-arn <arn>   Role that runs `sops edit` (Encrypt/Decrypt, repeatable, optional)
#     --decrypt-role-arn <arn>  Role that only decrypts, for example CI plan/apply (repeatable, optional)
#     --region <region>         Region of the key (default: AWS_REGION, AWS_DEFAULT_REGION or AWS CLI config)
#     --dry-run                 Print the key policy without calling AWS except to read the account ID
#     -h, --help                Display this help message
#
#   Every role option is optional. Without any, the key policy is the account root statement
#   only (the AWS default): whoever holds kms permissions through an IAM policy on the key
#   (Encrypt/Decrypt/DescribeKey to use it, kms:* to manage it) can act, so CI, SSO roles and
#   IAM users need no ARN here.
#
# Design Rules:
#   - Idempotent: an existing alias is reused; the key policy and the rotation setting are
#     re-applied so that the key converges to what this script defines.
#   - The key policy is owned by this script. Manual policy edits are overwritten on re-run.
#   - An existing alias is reused only when its key is an enabled symmetric key tagged
#     Purpose=sops (set by this script); any other key is never touched.
#   - Every role option is optional; with none, the policy is the root statement only and
#     IAM policies grant the access (works for CI, SSO roles and IAM users without ARNs here).
#   - Role ARNs must belong to the account of the caller.
#   - The account root statement stays in the policy so IAM policies keep working and the
#     key can never become unmanageable (AWS default key policy behavior). Because of it,
#     any IAM principal of the account whose identity policy allows kms:Decrypt on this key
#     (for example a policy with key/*) can also decrypt; the role lists only add grants.
#   - Admin roles, when given, manage the key (no PutKeyPolicy, no CreateGrant, no Encrypt/Decrypt);
#     policy changes go through the root statement, that is, through this script.
#     Editor and decrypt roles get the minimum actions.
#   - The policy contains no secret; it is built with jq and removed on exit.
#
# Output:
#   The key ARN on stdout (use it in .sops.yaml); diagnostics on stderr.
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
KEY_ALIAS=""
KEY_REGION=""
ADMIN_ROLE_ARNS=()
EDITOR_ROLE_ARNS=()
DECRYPT_ROLE_ARNS=()
POLICY_FILE=""
# Read by is_dry_run in scripts/lib/common.sh
export DRY_RUN="${DRY_RUN:-false}"

#######################################
# show_usage: Display script usage information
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
#   Exits with 0
#######################################
function show_usage {
    cat << EOF
Usage: $(basename "$0") --alias <alias> [options]

Description: Creates or converges the KMS key used by SOPS (see terraform/application/sops).
             Prints the key ARN on stdout.

Options:
  --alias <name>            Key alias, with or without the "alias/" prefix (required)
  --admin-role-arn <arn>    Role that manages the key, without use of it (repeatable, optional)
  --editor-role-arn <arn>   Role that runs "sops edit" (Encrypt/Decrypt, repeatable, optional)
  --decrypt-role-arn <arn>  Role that only decrypts, for example CI (repeatable, optional)
  --region <region>         Region of the key (default: AWS_REGION, AWS_DEFAULT_REGION or AWS CLI config)
  --dry-run                 Print the key policy without changing AWS
  -h, --help                Display this help message

Every role option is optional. Without any, the key policy is the account root statement only:
principals whose IAM policy allows kms actions on the key (Encrypt/Decrypt/DescribeKey) can use it.
Re-running overwrites the key policy with the one this script defines.

Example:
  $(basename "$0") --alias alias/example-dev-sops \\
    --admin-role-arn arn:aws:iam::123456789012:role/admin \\
    --editor-role-arn arn:aws:iam::123456789012:role/developer \\
    --decrypt-role-arn arn:aws:iam::123456789012:role/ci
EOF
    exit 0
}

#######################################
# parse_arguments: Parse command line arguments
#
# Globals:
#   KEY_ALIAS, KEY_REGION, ADMIN_ROLE_ARNS, EDITOR_ROLE_ARNS, DECRYPT_ROLE_ARNS, DRY_RUN
#
# Arguments:
#   $@ - All command line arguments passed to the script
#
# Outputs:
#   None
#
# Returns:
#   Exits with error on unknown or incomplete arguments
#######################################
function parse_arguments {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --alias)
                [[ $# -ge 2 ]] || error_exit "Option --alias requires a value"
                KEY_ALIAS="$2"
                shift 2
                ;;
            --admin-role-arn)
                [[ $# -ge 2 ]] || error_exit "Option --admin-role-arn requires a value"
                ADMIN_ROLE_ARNS+=("$2")
                shift 2
                ;;
            --editor-role-arn)
                [[ $# -ge 2 ]] || error_exit "Option --editor-role-arn requires a value"
                EDITOR_ROLE_ARNS+=("$2")
                shift 2
                ;;
            --decrypt-role-arn)
                [[ $# -ge 2 ]] || error_exit "Option --decrypt-role-arn requires a value"
                DECRYPT_ROLE_ARNS+=("$2")
                shift 2
                ;;
            --region)
                [[ $# -ge 2 ]] || error_exit "Option --region requires a value"
                KEY_REGION="$2"
                shift 2
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            -h | --help)
                show_usage
                ;;
            -*)
                error_exit "Unknown option: $1"
                ;;
            *)
                error_exit "Unexpected argument: $1"
                ;;
        esac
    done
}

#######################################
# build_key_policy: Write the key policy JSON to POLICY_FILE
#
# Globals:
#   ADMIN_ROLE_ARNS, EDITOR_ROLE_ARNS, DECRYPT_ROLE_ARNS, POLICY_FILE
#
# Arguments:
#   $1 - AWS account ID
#
# Outputs:
#   None (writes POLICY_FILE)
#
# Returns:
#   0 on success; the jq status on failure
#######################################
function build_key_policy {
    local account_id="$1"
    local admins editors decrypters

    admins=$(printf '%s\n' "${ADMIN_ROLE_ARNS[@]+"${ADMIN_ROLE_ARNS[@]}"}" | jq -R 'select(length > 0)' | jq -s .)
    editors=$(printf '%s\n' "${EDITOR_ROLE_ARNS[@]+"${EDITOR_ROLE_ARNS[@]}"}" | jq -R 'select(length > 0)' | jq -s .)
    decrypters=$(printf '%s\n' "${DECRYPT_ROLE_ARNS[@]+"${DECRYPT_ROLE_ARNS[@]}"}" | jq -R 'select(length > 0)' | jq -s .)

    # Root statement: wildcard action is the AWS default key policy; it keeps the key
    # manageable through IAM and prevents a lockout when the roles below are deleted.
    jq -n \
        --arg account_id "${account_id}" \
        --argjson admins "${admins}" \
        --argjson editors "${editors}" \
        --argjson decrypters "${decrypters}" \
        '{
          Version: "2012-10-17",
          Statement: (
            [
              {
                Sid: "EnableIamPolicies",
                Effect: "Allow",
                Principal: { AWS: ("arn:aws:iam::" + $account_id + ":root") },
                Action: "kms:*",
                Resource: "*"
              }
            ]
            + (if ($admins | length) > 0 then [{
                Sid: "AllowKeyAdministration",
                Effect: "Allow",
                Principal: { AWS: $admins },
                Action: [
                  "kms:CancelKeyDeletion", "kms:CreateAlias", "kms:DeleteAlias", "kms:DescribeKey",
                  "kms:DisableKey", "kms:DisableKeyRotation", "kms:EnableKey", "kms:EnableKeyRotation",
                  "kms:GetKeyPolicy", "kms:GetKeyRotationStatus", "kms:ListGrants",
                  "kms:ListKeyPolicies", "kms:ListResourceTags", "kms:RevokeGrant", "kms:ScheduleKeyDeletion",
                  "kms:TagResource", "kms:UntagResource", "kms:UpdateAlias", "kms:UpdateKeyDescription"
                ],
                Resource: "*"
              }] else [] end)
            + (if ($editors | length) > 0 then [{
                Sid: "AllowSopsEdit",
                Effect: "Allow",
                Principal: { AWS: $editors },
                Action: ["kms:Decrypt", "kms:DescribeKey", "kms:Encrypt"],
                Resource: "*"
              }] else [] end)
            + (if ($decrypters | length) > 0 then [{
                Sid: "AllowSopsDecrypt",
                Effect: "Allow",
                Principal: { AWS: $decrypters },
                Action: ["kms:Decrypt", "kms:DescribeKey"],
                Resource: "*"
              }] else [] end)
          )
        }' > "${POLICY_FILE}"
}

#######################################
# check_key_adoptable: Check that an existing key may be reused by this script
#
# Globals:
#   KEY_ALIAS, KEY_REGION
#
# Arguments:
#   $1 - Key ID
#
# Outputs:
#   The reason to stderr when the key must not be reused
#
# Returns:
#   0 when the key is enabled, symmetric and tagged Purpose=sops; 1 otherwise
#######################################
function check_key_adoptable {
    local key_id="$1"
    local state spec purpose

    if ! read -r state spec < <(aws kms describe-key --region "${KEY_REGION}" --key-id "${key_id}" \
        --query 'KeyMetadata.[KeyState,KeySpec]' --output text); then
        echo "ERROR: Failed to read the key behind ${KEY_ALIAS}" >&2
        return 1
    fi
    if [[ ${state} != "Enabled" ]]; then
        echo "ERROR: ${KEY_ALIAS} points at a key in state ${state}; it must be Enabled" >&2
        return 1
    fi
    if [[ ${spec} != "SYMMETRIC_DEFAULT" ]]; then
        echo "ERROR: ${KEY_ALIAS} points at a key of spec ${spec}; SYMMETRIC_DEFAULT is required" >&2
        return 1
    fi
    purpose=$(aws kms list-resource-tags --region "${KEY_REGION}" --key-id "${key_id}" \
        --query "Tags[?TagKey=='Purpose'].TagValue | [0]" --output text) || {
        echo "ERROR: Failed to read the tags of the key behind ${KEY_ALIAS}" >&2
        return 1
    }
    if [[ ${purpose} != "sops" ]]; then
        echo "ERROR: ${KEY_ALIAS} points at a key without the tag Purpose=sops; refusing to overwrite its policy" >&2
        return 1
    fi
}

#######################################
# check_role_accounts: Check that every role ARN belongs to the caller's account
#
# Globals:
#   ADMIN_ROLE_ARNS, EDITOR_ROLE_ARNS, DECRYPT_ROLE_ARNS
#
# Arguments:
#   $1 - AWS account ID
#
# Outputs:
#   The offending ARN to stderr
#
# Returns:
#   0 when all roles are in the account; 1 otherwise
#######################################
function check_role_accounts {
    local account_id="$1"
    local arn

    for arn in "${ADMIN_ROLE_ARNS[@]+"${ADMIN_ROLE_ARNS[@]}"}" "${EDITOR_ROLE_ARNS[@]+"${EDITOR_ROLE_ARNS[@]}"}" "${DECRYPT_ROLE_ARNS[@]+"${DECRYPT_ROLE_ARNS[@]}"}"; do
        if [[ ${arn} != "arn:aws:iam::${account_id}:role/"* ]]; then
            echo "ERROR: Role ARN is not in account ${account_id}: ${arn}" >&2
            return 1
        fi
    done
}

#######################################
# cleanup: Remove the temporary policy file
#
# Globals:
#   POLICY_FILE
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0
#######################################
function cleanup {
    if [[ -n ${POLICY_FILE} && -f ${POLICY_FILE} ]]; then
        rm -f "${POLICY_FILE}"
    fi
    return 0
}

#######################################
# find_key_arn: Print the ARN of the key behind the alias, if it exists
#
# Globals:
#   KEY_ALIAS, KEY_REGION
#
# Arguments:
#   None
#
# Outputs:
#   The key ARN on stdout; nothing when the alias does not exist
#
# Returns:
#   0 when the alias exists, 1 when it does not, 2 when the lookup failed for another
#   reason (the message goes to stderr). The caller must not treat 2 as "does not exist":
#   error_exit inside $(...) would only leave the subshell.
#######################################
function find_key_arn {
    local output errors err_file
    # stderr goes to a file so that CLI warnings on success never end up in the ARN
    err_file=$(mktemp)
    if ! output=$(aws kms describe-key --region "${KEY_REGION}" --key-id "${KEY_ALIAS}" --query 'KeyMetadata.Arn' --output text 2> "${err_file}"); then
        errors=$(< "${err_file}")
        rm -f "${err_file}"
        if [[ ${errors} == *NotFoundException* ]]; then
            return 1
        fi
        echo "ERROR: Failed to describe ${KEY_ALIAS}: ${errors}" >&2
        return 2
    fi
    rm -f "${err_file}"
    echo "${output}"
}

#######################################
# validate_arguments: Validate required arguments and normalize the alias
#
# Globals:
#   KEY_ALIAS, KEY_REGION, ADMIN_ROLE_ARNS, EDITOR_ROLE_ARNS, DECRYPT_ROLE_ARNS
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   Exits with error when an argument is missing or malformed
#######################################
function validate_arguments {
    local arn

    [[ -n ${KEY_ALIAS} ]] || error_exit "Option --alias is required"
    KEY_ALIAS="alias/${KEY_ALIAS#alias/}"
    [[ ${KEY_ALIAS} =~ ^alias/[A-Za-z0-9/_-]+$ ]] || error_exit "Invalid alias: ${KEY_ALIAS}"
    [[ ${KEY_ALIAS} != alias/aws/* ]] || error_exit "Alias must not start with alias/aws/: ${KEY_ALIAS}"

    for arn in "${ADMIN_ROLE_ARNS[@]+"${ADMIN_ROLE_ARNS[@]}"}" "${EDITOR_ROLE_ARNS[@]+"${EDITOR_ROLE_ARNS[@]}"}" "${DECRYPT_ROLE_ARNS[@]+"${DECRYPT_ROLE_ARNS[@]}"}"; do
        [[ ${arn} =~ ^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_/-]+$ ]] || error_exit "Invalid IAM role ARN: ${arn}"
    done

    if [[ -z ${KEY_REGION} ]]; then
        KEY_REGION=$(get_aws_region)
    fi
}

#######################################
# main: Create or converge the SOPS KMS key
#
# Globals:
#   KEY_ALIAS, KEY_REGION, POLICY_FILE
#
# Arguments:
#   $@ - Command line arguments
#
# Outputs:
#   The key ARN on stdout
#
# Returns:
#   0 on success; exits non-zero on failure
#######################################
function main {
    parse_arguments "$@"
    require_dependencies aws jq
    validate_arguments

    POLICY_FILE=$(mktemp)
    trap cleanup EXIT

    local account_id key_arn key_id lookup_status
    account_id=$(get_aws_account_id) || error_exit "Failed to get the AWS account ID. Check AWS credentials."
    check_role_accounts "${account_id}" || exit 1
    build_key_policy "${account_id}"

    if is_dry_run; then
        echo_section "Dry run: key policy for ${KEY_ALIAS} (${KEY_REGION})"
        jq . "${POLICY_FILE}"
        return 0
    fi

    lookup_status=0
    key_arn=$(find_key_arn) || lookup_status=$?
    if [[ ${lookup_status} -eq 2 ]]; then
        exit 1
    fi

    if [[ ${lookup_status} -eq 0 ]]; then
        echo_section "Reusing ${KEY_ALIAS}"
        key_id="${key_arn##*/}"
        check_key_adoptable "${key_id}" || exit 1
        execute_command aws kms put-key-policy --region "${KEY_REGION}" --key-id "${key_id}" \
            --policy-name default --policy "file://${POLICY_FILE}"
    else
        echo_section "Creating ${KEY_ALIAS}"
        key_id=$(aws kms create-key --region "${KEY_REGION}" \
            --description "SOPS encryption key (${KEY_ALIAS})" \
            --policy "file://${POLICY_FILE}" \
            --tags "TagKey=Name,TagValue=${KEY_ALIAS#alias/}" "TagKey=Purpose,TagValue=sops" \
            --query 'KeyMetadata.KeyId' --output text) || error_exit "Failed to create the key"
        # A failure from here on must report the key ID, otherwise the next run creates a second key
        if ! execute_command aws kms create-alias --region "${KEY_REGION}" --alias-name "${KEY_ALIAS}" --target-key-id "${key_id}" \
            || ! key_arn=$(aws kms describe-key --region "${KEY_REGION}" --key-id "${key_id}" --query 'KeyMetadata.Arn' --output text); then
            echo "ERROR: Key ${key_id} was created but ${KEY_ALIAS} is not set up. Create the alias for it, or delete it with: aws kms schedule-key-deletion --region ${KEY_REGION} --key-id ${key_id} --pending-window-in-days 7" >&2
            exit 1
        fi
    fi

    execute_command aws kms enable-key-rotation --region "${KEY_REGION}" --key-id "${key_id}"

    echo "${key_arn}"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
