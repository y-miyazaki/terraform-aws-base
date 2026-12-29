#!/bin/bash
#######################################
# Description: Terraform-specific utility functions for shell scripts
#
# Usage: source /path/to/scripts/lib/terraform.sh
#
# This library provides Terraform-related functions:
# - Terraform environment validation
# - Standard Terraform workflow operations
# - Backend configuration management
# - Plugin cache management
#
# Output:
# - None (library file, sourced by other scripts)
#
# Design Rules:
# - Requires common.sh to be loaded first
# - Requires terraform CLI as external dependency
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
# terraform_apply: Apply Terraform configuration
#
# Description:
#   Applies the Terraform configuration to create or update infrastructure
#
# Globals:
#   None
#
# Arguments:
#   $1 - Environment name (optional, uses ENV if not provided)
#   $2 - Plan file path (optional, if provided, applies from plan file; must exist)
#   $3 - Auto-approve flag (optional, "auto-approve" to skip confirmation)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   terraform_apply "production" "plan.tfplan" "auto-approve"
#
#######################################
function terraform_apply {
    local env_name="${1:-${ENV:-}}"
    local plan_file="${2:-}"
    local auto_approve="${3:-}"

    echo_section "Terraform apply"

    # Terraform stops parsing flags at the first positional argument, so flags must precede the plan file
    local apply_flags=()
    if [[ $auto_approve == "auto-approve" ]]; then
        apply_flags=(-auto-approve)
    fi

    local apply_cmd=()
    if [[ -n $plan_file ]]; then
        # An explicit plan file must exist: never fall back to an unreviewed fresh apply
        if [[ ! -f $plan_file ]]; then
            error_exit "Plan file not found: $plan_file"
        fi
        # Apply from plan file
        apply_cmd=(terraform apply ${apply_flags[@]+"${apply_flags[@]}"} "$plan_file")
    else
        # Direct apply with variables
        local var_file="terraform.${env_name}.tfvars"
        if [[ ! -f $var_file ]]; then
            error_exit "Variables file not found: $var_file"
        fi
        apply_cmd=(terraform apply ${apply_flags[@]+"${apply_flags[@]}"} "-var-file=$var_file")
    fi

    if ! execute_command "${apply_cmd[@]}"; then
        error_exit "Failed to apply Terraform configuration"
    fi

    log "INFO" "Terraform configuration applied successfully"
}

#######################################
# terraform_destroy: Destroy Terraform resources
#
# Description:
#   Destroys all resources managed by the Terraform configuration
#
# Globals:
#   None
#
# Arguments:
#   $1 - Environment name (optional, uses ENV if not provided)
#   $2 - Auto-approve flag (optional, "auto-approve" to skip confirmation)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   terraform_destroy "staging" "auto-approve"
#
#######################################
function terraform_destroy {
    local env_name="${1:-${ENV:-}}"
    local auto_approve="${2:-}"
    local var_file="terraform.${env_name}.tfvars"

    echo_section "Terraform destroy"

    # Check if variables file exists
    if [[ ! -f $var_file ]]; then
        error_exit "Variables file not found: $var_file"
    fi

    local destroy_cmd=(terraform destroy "-var-file=$var_file")

    # Add auto-approve if specified
    if [[ $auto_approve == "auto-approve" ]]; then
        destroy_cmd+=(--auto-approve)
    fi

    if ! execute_command "${destroy_cmd[@]}"; then
        error_exit "Failed to destroy Terraform resources"
    fi

    log "INFO" "Terraform resources destroyed successfully"
}

#######################################
# terraform_format: Format Terraform configuration files
#
# Description:
#   Formats Terraform configuration files or checks formatting compliance
#
# Globals:
#   None
#
# Arguments:
#   $1 - Check only mode (optional, "check" to only check formatting)
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 if formatting issues found (in check mode)
#
# Usage:
#   terraform_format "check"
#
#######################################
function terraform_format {
    local check_mode="${1:-}"

    if [[ $check_mode == "check" ]]; then
        echo_section "Terraform format check"
        if execute_command terraform fmt -check -diff -recursive; then
            log "INFO" "Terraform files are properly formatted"
            return 0
        else
            log "ERROR" "Terraform files need formatting"
            return 1
        fi
    else
        echo_section "Terraform format"
        execute_command terraform fmt -recursive || return 1
        log "INFO" "Terraform files formatted"
    fi
}

#######################################
# terraform_get_workspace: Get current Terraform workspace
#
# Description:
#   Returns the name of the currently selected Terraform workspace
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Current workspace name to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   current_workspace=$(terraform_get_workspace)
#
#######################################
function terraform_get_workspace {
    terraform workspace show 2> /dev/null || echo "default"
}

#######################################
# terraform_init: Initialize Terraform with backend configuration
#
# Description:
#   Initializes Terraform with the specified backend configuration
#
# Globals:
#   None
#
# Arguments:
#   $1 - Environment name (optional, uses ENV if not provided)
#   $2 - Additional init options (optional; split on whitespace, no shell quoting)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   terraform_init "production" "-upgrade"
#
#######################################
function terraform_init {
    local env_name="${1:-${ENV:-}}"
    local additional_options="${2:-}"
    local backend_config="terraform.${env_name}.tfbackend"

    echo_section "Terraform initialization"

    # Check if backend config file exists
    if [[ ! -f $backend_config ]]; then
        error_exit "Backend configuration file not found: $backend_config"
    fi

    local init_cmd=(terraform init -reconfigure "-backend-config=$backend_config")
    if [[ -n $additional_options ]]; then
        # Whitespace-separated options become separate arguments; no shell parsing is applied
        local init_extra=()
        read -ra init_extra <<< "$additional_options"
        init_cmd+=(${init_extra[@]+"${init_extra[@]}"})
    fi

    if ! execute_command "${init_cmd[@]}"; then
        error_exit "Failed to initialize Terraform"
    fi

    log "INFO" "Terraform initialized with backend config: $backend_config"
}

#######################################
# terraform_lint: Run tflint on Terraform configuration
#
# Description:
#   Runs tflint to lint Terraform configuration files
#
# Globals:
#   None
#
# Arguments:
#   $1 - Recursive mode (optional, "recursive" to run recursively)
#
# Outputs:
#   None
#
# Returns:
#   0 on success, 1 on lint failure
#
# Usage:
#   terraform_lint "recursive"
#
#######################################
function terraform_lint {
    local recursive_mode="${1:-}"

    echo_section "Terraform linting"

    local lint_cmd=(tflint)

    # Use root .tflint.hcl if it exists and no explicit config is specified
    local root_config
    root_config="$(git rev-parse --show-toplevel 2> /dev/null)/.tflint.hcl"
    if [[ -f $root_config ]]; then
        lint_cmd+=("--config=$root_config")
        # Initialize plugins before linting
        log "INFO" "Initializing tflint plugins..."
        if ! execute_command tflint --init "--config=$root_config"; then
            log "ERROR" "tflint --init failed"
            return 1
        fi
    fi

    if [[ $recursive_mode == "recursive" ]]; then
        lint_cmd+=(--recursive)
    fi

    if ! execute_command "${lint_cmd[@]}"; then
        log "ERROR" "tflint found issues in Terraform configuration"
        return 1
    fi

    log "INFO" "Terraform configuration linting passed"
}

#######################################
# terraform_plan: Create Terraform plan
#
# Description:
#   Creates a Terraform execution plan
#
# Globals:
#   None
#
# Arguments:
#   $1 - Environment name (optional, uses ENV if not provided)
#   $2 - Plan file path (optional, defaults to terraform.tfplan)
#   $3 - Additional plan options (optional; split on whitespace, no shell quoting)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   terraform_plan "production" "plan.tfplan" "-target=aws_instance.example"
#
#######################################
function terraform_plan {
    local env_name="${1:-${ENV:-}}"
    local plan_file="${2:-terraform.tfplan}"
    local additional_options="${3:-}"
    local var_file="terraform.${env_name}.tfvars"

    echo_section "Terraform plan"

    # Check if variables file exists
    if [[ ! -f $var_file ]]; then
        error_exit "Variables file not found: $var_file"
    fi

    local plan_cmd=(terraform plan "-out=$plan_file" "-var-file=$var_file")
    if [[ -n $additional_options ]]; then
        # Whitespace-separated options become separate arguments; no shell parsing is applied
        local plan_extra=()
        read -ra plan_extra <<< "$additional_options"
        plan_cmd+=(${plan_extra[@]+"${plan_extra[@]}"})
    fi

    if ! execute_command "${plan_cmd[@]}"; then
        error_exit "Failed to create Terraform plan"
    fi

    log "INFO" "Terraform plan created: $plan_file"
}

#######################################
# terraform_select_workspace: Switch Terraform workspace
#
# Description:
#   Switches to the specified Terraform workspace, creating it if it doesn't exist
#
# Globals:
#   None
#
# Arguments:
#   $1 - Workspace name
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   terraform_select_workspace "development"
#
#######################################
function terraform_select_workspace {
    local workspace="$1"

    if [[ -z $workspace ]]; then
        error_exit "Workspace name is required"
    fi

    # Check if workspace exists, create if it doesn't
    if ! terraform workspace select "$workspace" 2> /dev/null; then
        log "INFO" "Creating new workspace: $workspace"
        if ! execute_command terraform workspace new "$workspace"; then
            error_exit "Failed to create Terraform workspace: $workspace"
        fi
    fi

    log "INFO" "Switched to workspace: $workspace"
}

#######################################
# terraform_validate: Validate Terraform configuration
#
# Description:
#   Validates the Terraform configuration files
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
#   0 on success, 1 on validation failure
#
# Usage:
#   terraform_validate
#
#######################################
function terraform_validate {
    echo_section "Terraform validation"

    if ! execute_command terraform validate; then
        log "ERROR" "Terraform configuration validation failed"
        return 1
    fi

    log "INFO" "Terraform configuration is valid"
}

#######################################
# terraform_workflow: Run complete Terraform workflow
#
# Description:
#   Runs a complete Terraform workflow including init, validate, and specified action
#
# Globals:
#   None
#
# Arguments:
#   $1 - Environment name (optional, uses ENV if not provided)
#   $2 - Workflow type (optional: "plan", "apply", "destroy", defaults to "apply")
#   $3 - Auto-approve flag (optional, "auto-approve" to skip confirmation)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on failure)
#
# Usage:
#   terraform_workflow "production" "apply" "auto-approve"
#
#######################################
function terraform_workflow {
    local env_name="${1:-${ENV:-}}"
    local workflow_type="${2:-apply}"
    local auto_approve="${3:-}"

    # Validate environment
    validate_terraform_env "$env_name"

    # Initialize Terraform
    terraform_init "$env_name"

    # Validate configuration (terraform_validate returns 1 on failure; stop before plan/apply)
    terraform_validate || error_exit "Terraform validation failed; aborting workflow"

    # Execute workflow based on type
    case "$workflow_type" in
        "plan")
            terraform_plan "$env_name"
            ;;
        "apply")
            terraform_apply "$env_name" "" "$auto_approve"
            ;;
        "destroy")
            terraform_destroy "$env_name" "$auto_approve"
            ;;
        *)
            error_exit "Unknown workflow type: $workflow_type. Use 'plan', 'apply', or 'destroy'."
            ;;
    esac

    log "INFO" "Terraform workflow completed: $workflow_type"
}

#######################################
# validate_terraform_env: Validate Terraform environment variables
#
# Description:
#   Validates required Terraform environment variables and dependencies
#
# Globals:
#   None
#
# Arguments:
#   $1 - Environment name (optional, uses ENV if not provided)
#
# Outputs:
#   None
#
# Returns:
#   None (exits on validation failure)
#
# Usage:
#   validate_terraform_env "production"
#
#######################################
function validate_terraform_env {
    local env_name="${1:-${ENV:-}}"

    # The environment may come from the argument or ENV; do not require ENV when it is passed
    if [[ -z ${env_name} ]]; then
        error_exit "Environment name is required (argument or ENV)"
    fi

    # The name is embedded in file names (terraform.<env>.tfvars); keep it to a safe character set
    if [[ ! $env_name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
        error_exit "Invalid environment name: $env_name (allowed: letters, digits, '.', '_', '-')"
    fi

    # Validate required environment variables
    validate_env_vars "TF_PLUGIN_CACHE_DIR"

    # Validate dependencies
    require_dependencies "terraform"

    # Create plugin cache directory
    if [[ -n ${TF_PLUGIN_CACHE_DIR} ]]; then
        if ! execute_command mkdir -p -- "${TF_PLUGIN_CACHE_DIR}"; then
            error_exit "Failed to create Terraform plugin cache directory: ${TF_PLUGIN_CACHE_DIR}"
        fi
        log "INFO" "Terraform plugin cache directory: ${TF_PLUGIN_CACHE_DIR}"
    fi

    log "INFO" "Terraform environment validated for: $env_name"
}
