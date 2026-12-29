#!/bin/bash
#######################################
# Description: Hook for tflint.
#              Lints and fixes changed Terraform files and reports failures
#              in the appropriate format for the active AI agent.
#
# Usage: Called by apm hook runner (not invoked directly).
#        Receives hook event JSON via stdin.
#
# Design Rules:
#   - Exit 0 if tool not found or no changed files (silent skip)
#   - Call report_failure on lint failure (agent-aware error signal)
#   - Skip (exit 0) once the same working-tree state was reported HOOK_BLOCK_LIMIT times
#     (default 2) in this session; any file change re-runs the tool
#   - Supports Kiro CLI, Claude Code, Copilot CLI, Cursor, Antigravity, VS Code
#######################################

# Error handling: exit on error, unset variable, or failed pipeline
set -euo pipefail

# Secure defaults
umask 027
export LC_ALL=C.UTF-8

# Capture stdin (hook event JSON) for agent detection.
# Pipe is consumed once; must be read before any other stdin operation.
HOOK_STDIN_DATA=""
if [[ ! -t 0 ]]; then
    HOOK_STDIN_DATA=$(cat)
fi

#######################################
# blocked_state_file: Resolve the per-session, per-hook file that stores the blocked state
#
# Globals:
#   HOOK_STDIN_DATA - hook event JSON (session_id / conversation_id / sessionId / conversationId)
#   TMPDIR          - optional base directory (default /tmp)
#
# Arguments:
#   None
#
# Outputs:
#   State file path to stdout
#
# Returns:
#   0 always
#
#######################################
function blocked_state_file {
    local session name
    session=$(printf '%s' "${HOOK_STDIN_DATA:-}" | jq -r '.session_id // .conversation_id // .sessionId // .conversationId // empty' 2> /dev/null || true)
    session=$(printf '%s' "${session:-nosession}" | tr -c 'A-Za-z0-9_-' '_')
    name=$(basename "${BASH_SOURCE[0]}" .sh)
    printf '%s/hook-state-%s/%s__%s\n' "${TMPDIR:-/tmp}" "$(id -u)" "${session:0:64}" "$name"
}

#######################################
# clear_blocked_state: Forget the blocked state (hash and session counts) after a passing run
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
#   0 always
#
#######################################
function clear_blocked_state {
    rm -f "$(blocked_state_file)" 2> /dev/null || true
}

#######################################
# collapse_reason_for_cursor_display: Flatten multiline hook reasons for Cursor stop UI
#
# Globals:
#   None
#
# Arguments:
#   $1 - reason text
#
# Outputs:
#   Single-line reason on stdout
#
# Returns:
#   None
#
#######################################
function collapse_reason_for_cursor_display {
    local text="$1"
    printf '%s' "$text" | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g;s/^[[:space:]]*//;s/[[:space:]]*$//'
}
#######################################
# compute_state_hash: Hash the working-tree change state (tracked diff + untracked content)
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Hex digest to stdout (empty when no hash command is available)
#
# Returns:
#   0 always
#
#######################################
function compute_state_hash {
    local -a hasher
    if command -v sha256sum > /dev/null 2>&1; then
        hasher=(sha256sum)
    elif command -v shasum > /dev/null 2>&1; then
        hasher=(shasum -a 256)
    else
        return 0
    fi

    {
        git diff HEAD 2> /dev/null || true
        git ls-files --others --exclude-standard -z 2> /dev/null | xargs -0 -r "${hasher[@]}" 2> /dev/null || true
    } | "${hasher[@]}" | cut -d' ' -f1
}

#######################################
# emit_json_with_reason: Build hook JSON via stdin (avoids ARG_MAX)
#
# Globals:
#   None
#
# Arguments:
#   $1 - reason text
#   $2 - jq filter using . for the reason value
#
# Outputs:
#   JSON object to stdout
#
# Returns:
#   None
#######################################
function emit_json_with_reason {
    local text="$1"
    local jq_filter="$2"
    truncate_reason_text "$text" | jq -Rs "$jq_filter"
}

#######################################
# get_changed_dirs: Collect unique Terraform module directories with changes
#
# Description:
#   Gathers modified/added/removed/untracked .tf, .tfvars and .hcl files from git and maps
#   each to its Terraform module: the nearest existing directory at or above the file that
#   holds a .tf file. Removed files and files in directories without .tf files therefore
#   select the surviving module that may reference them. Files with no module are skipped.
#   Each git command is guarded with || true to prevent pipefail from terminating the script.
#
# Globals:
#   None
#
# Arguments:
#   None
#
# Outputs:
#   Newline-separated unique directory list to stdout
#
# Returns:
#   0 on success
#
# Usage:
#   mapfile -t dirs < <(get_changed_dirs)
#
#######################################
function get_changed_dirs {
    local path dir

    while IFS= read -r path; do
        [[ -z ${path} ]] && continue
        dir=$(dirname "${path}")
        while ! has_tf_files "${dir}" && [[ ${dir} != "." && ${dir} != "/" ]]; do
            dir=$(dirname "${dir}")
        done
        if has_tf_files "${dir}"; then
            printf '%s\n' "${dir}"
        fi
    done < <(
        {
            git -c core.quotePath=false diff --name-only --no-renames -- '*.tf' '*.tfvars' '*.hcl' 2> /dev/null || true
            git -c core.quotePath=false diff --cached --name-only --no-renames -- '*.tf' '*.tfvars' '*.hcl' 2> /dev/null || true
            git -c core.quotePath=false ls-files --others --exclude-standard -- '*.tf' '*.tfvars' '*.hcl' 2> /dev/null || true
        } | awk 'NF' | sort -u
    ) | sort -u
}

#######################################
# has_tf_files: Check whether a directory directly contains a .tf file
#
# Globals:
#   None
#
# Arguments:
#   $1 - Directory path
#
# Outputs:
#   None
#
# Returns:
#   0 if the directory exists and holds a .tf file, 1 otherwise
#
# Usage:
#   has_tf_files "modules/vpc"
#
#######################################
function has_tf_files {
    [[ -d $1 ]] && [[ -n $(find "$1" -maxdepth 1 -type f -name '*.tf' -print -quit 2> /dev/null) ]]
}

#######################################
# is_blocked_state: Decide from the saved state whether the hook should let the agent stop
#
# Description:
#   One shared decision, controlled by variables the hook sets in main (all optional):
#   the same state reported HOOK_BLOCK_LIMIT times, or the session reported HOOK_SESSION_LIMIT
#   times in total. stop_hook_active is not consulted: a changed state is asked about again.
#   While subagents or workflows run (background_tasks of the Claude Code Stop event) the hook also passes and
#   records nothing: the tree is still being edited, and the stop after they finish checks it.
#   Background shells and teammates do not count: a dev server or an idle teammate would silence
#   the hook for the whole session.
#   After the session limit the hook no longer runs its check unless it clears the state earlier
#   (a hook with a cheap clean-tree test, such as review_gate.sh, does).
#
# Globals:
#   HOOK_BLOCK_LIMIT - max reports per unchanged state (default 2)
#   HOOK_SESSION_LIMIT - max reports per session across changing states (default 0 = unlimited)
#   HOOK_STATE_HASH - state hash captured at hook start
#   HOOK_STDIN_DATA - hook event JSON (background_tasks)
#
# Arguments:
#   None
#
# Outputs:
#   None
#
# Returns:
#   0 when the hook should pass (limit reached or agents running), 1 when it should report
#
#######################################
function is_blocked_state {
    if printf '%s' "${HOOK_STDIN_DATA:-}" | jq -e 'any(.background_tasks[]?; (.type == "subagent" or .type == "workflow") and .status == "running")' > /dev/null 2>&1; then
        return 0
    fi

    local current="${HOOK_STATE_HASH:-}"
    [[ -n $current ]] || return 1

    local limit="${HOOK_BLOCK_LIMIT:-2}" session_limit="${HOOK_SESSION_LIMIT:-0}"
    [[ $limit =~ ^[0-9]+$ ]] || limit=2
    [[ $session_limit =~ ^[0-9]+$ ]] || session_limit=0

    local file saved="" count=0 total=0
    file=$(blocked_state_file)
    [[ -f $file ]] || return 1
    read -r saved count total < "$file" || true
    [[ ${count:-0} =~ ^[0-9]+$ ]] || count=0
    [[ ${total:-0} =~ ^[0-9]+$ ]] || total=0
    if ((session_limit > 0 && total >= session_limit)); then
        return 0
    fi
    [[ $saved == "$current" ]] || return 1
    ((count >= limit))
}

#######################################
# record_blocked_state: Count one more report for the post-run state
#
# Description:
#   Re-hashes after the tool ran so auto-fixes made by the tool itself are included.
#   The per-state count restarts at 1 when the state differs from the stored one;
#   the session total keeps counting until clear_blocked_state.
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
#   0 always
#
#######################################
function record_blocked_state {
    local hash file saved="" count=0 total=0
    hash=$(compute_state_hash)
    [[ -n $hash ]] || return 0
    file=$(blocked_state_file)
    if [[ -f $file ]]; then
        read -r saved count total < "$file" || true
    fi
    [[ ${count:-0} =~ ^[0-9]+$ ]] || count=0
    [[ ${total:-0} =~ ^[0-9]+$ ]] || total=0
    if [[ $saved == "$hash" ]]; then
        count=$((count + 1))
    else
        count=1
    fi
    total=$((total + 1))
    {
        mkdir -p "$(dirname "$file")" \
            && printf '%s %s %s\n' "$hash" "$count" "$total" > "$file"
    } 2> /dev/null || true
}

#######################################
# report_failure: Emit error in the format the current agent expects, then exit.
#
# Description:
#   Identifies the AI agent from HOOK_STDIN_DATA structure, then returns
#   the agent-specific response format for Stop events.
#
# Globals:
#   None
#
# Arguments:
#   $1 - reason: Human-readable description of what failed and how to fix it
#
# Outputs:
#   Writes JSON to stdout or errors to stderr
#
# Returns:
#   Exits with 0 or 2
#
# Usage:
#   report_failure "tflint found issues: ..."
#
#######################################
function report_failure {
    local reason="$1"
    record_blocked_state
    local agent=""
    local hook_event=""

    # Step 1: Detect agent (agent-first strategy)
    if [[ -n $HOOK_STDIN_DATA ]]; then
        # 1. Antigravity (highest priority - unique fields)
        if echo "$HOOK_STDIN_DATA" | jq -e ".terminationReason" > /dev/null 2>&1; then
            agent="antigravity"
        elif echo "$HOOK_STDIN_DATA" | jq -e ".toolCall" > /dev/null 2>&1; then
            agent="antigravity"

        # 2. Check for hook_event_name first (most reliable discriminator)
        elif echo "$HOOK_STDIN_DATA" | jq -e 'has("cursor_version") or has("generation_id") or has("workspace_roots")' > /dev/null 2>&1; then
            agent="cursor"
            hook_event=$(echo "$HOOK_STDIN_DATA" | jq -r '.hook_event_name // "stop"' 2> /dev/null)
        elif echo "$HOOK_STDIN_DATA" | jq -e ".hook_event_name" > /dev/null 2>&1; then
            hook_event=$(echo "$HOOK_STDIN_DATA" | jq -r '.hook_event_name' 2> /dev/null)

            # Check event name pattern to determine agent type
            if grep -qE '^(afterFileEdit|beforeShellExecution|beforeMCPExecution|beforeReadFile)$' <<< "$hook_event"; then
                # camelCase with Cursor-only event names
                agent="cursor"
            elif grep -qE '^(Stop|PostToolUse|PreToolUse)$' <<< "$hook_event"; then
                # PascalCase = Claude Code
                agent="claude_code"
            elif grep -qE '^(stop|postToolUse|preToolUse|agentSpawn|userPromptSubmit)$' <<< "$hook_event"; then
                # camelCase with Kiro values = Kiro
                agent="kiro"
            else
                # Default to Claude Code for unknown PascalCase
                agent="claude_code"
            fi

        # 3. Copilot CLI (env var or Copilot-unique fields, no hook_event_name)
        elif [[ -n ${GITHUB_COPILOT_API_TOKEN:-} ]] \
            || echo "$HOOK_STDIN_DATA" | jq -e '.transcriptPath // .stopReason // .stop_reason // .toolResult // .tool_result' > /dev/null 2>&1; then
            agent="copilot"
            if echo "$HOOK_STDIN_DATA" | jq -e ".stopReason" > /dev/null 2>&1; then
                hook_event="agentStop"
            elif echo "$HOOK_STDIN_DATA" | jq -e ".toolResult" > /dev/null 2>&1; then
                hook_event="postToolUse"
            elif echo "$HOOK_STDIN_DATA" | jq -e ".toolName" > /dev/null 2>&1; then
                hook_event="preToolUse"
            fi

        # 4. VS Code extension (fallback based on vscode-specific fields)
        elif echo "$HOOK_STDIN_DATA" | jq -e 'has("stop_hook_active") or has("tool_use_id")' > /dev/null 2>&1; then
            agent="vscode"
            if echo "$HOOK_STDIN_DATA" | jq -e 'has("stop_hook_active")' > /dev/null 2>&1; then
                hook_event="Stop"
            elif echo "$HOOK_STDIN_DATA" | jq -e 'has("tool_use_id")' > /dev/null 2>&1; then
                hook_event="PostToolUse"
            fi
        fi
    fi

    # Final fallback: env var check
    if [[ -z $agent && -n ${GITHUB_COPILOT_API_TOKEN:-} ]]; then
        agent="copilot"
    fi

    # Step 2: Build response per agent spec (A-Z order)
    if [[ $agent == "cursor" && $hook_event == "stop" ]]; then
        reason=$(collapse_reason_for_cursor_display "$reason")
    fi

    case "$agent" in
        antigravity)
            emit_json_with_reason "$reason" '{decision: "continue", reason: .}'
            exit 0
            ;;
        claude_code)
            if [[ $hook_event == "Stop" ]]; then
                emit_json_with_reason "$reason" '{decision: "block", reason: .}'
                exit 0
            elif [[ $hook_event == "PostToolUse" ]]; then
                emit_json_with_reason "$reason" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: .}}'
                exit 0
            else
                echo "$reason" >&2
                exit 2
            fi
            ;;
        copilot)
            case "$hook_event" in
                Stop | agentStop)
                    emit_json_with_reason "$reason" '{decision: "block", reason: .}'
                    exit 0
                    ;;
                PostToolUse | postToolUse)
                    emit_json_with_reason "$reason" '{additionalContext: .}'
                    exit 0
                    ;;
                *)
                    echo "$reason" >&2
                    exit 2
                    ;;
            esac
            ;;
        cursor)
            if [[ $hook_event == "stop" ]]; then
                emit_json_with_reason "$reason" '{followup_message: .}'
                exit 0
            else
                echo "$reason" >&2
                exit 2
            fi
            ;;
        kiro)
            if [[ $hook_event == "stop" ]]; then
                emit_json_with_reason "$reason" '{decision: "block", reason: .}'
                exit 0
            else
                echo "$reason" >&2
                exit 2
            fi
            ;;
        vscode)
            if [[ $hook_event == "Stop" ]]; then
                emit_json_with_reason "$reason" '{hookSpecificOutput: {hookEventName: "Stop", decision: "block", reason: .}}'
                exit 0
            elif [[ $hook_event == "PostToolUse" ]]; then
                emit_json_with_reason "$reason" '{decision: "block", reason: ., hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: .}}'
                exit 0
            else
                echo "$reason" >&2
                exit 2
            fi
            ;;
        *)
            echo "$reason" >&2
            exit 2
            ;;
    esac
}

#######################################
# truncate_reason_text: Cap reason size for agent responses
#
# Globals:
#   REASON_TRUNCATE_CHARS - optional max characters (default 32768)
#
# Arguments:
#   $1 - text to truncate (printed to stdout)
#
# Outputs:
#   Truncated text to stdout
#
# Returns:
#   None
#######################################
function truncate_reason_text {
    local text="$1"
    local max_chars="${REASON_TRUNCATE_CHARS:-32768}"
    if ((${#text} > max_chars)); then
        printf '%s\n...[truncated]' "${text:0:max_chars}"
    else
        printf '%s' "$text"
    fi
}

#######################################
# main: Entry point
#
# Description:
#   Runs tflint on the Terraform module (nearest directory with .tf files) of each changed
#   Terraform file, including removed files.
#   Collects failures and calls report_failure with a summary.
#
#   Config resolution: module-local .tflint.hcl takes priority, falling
#   back to repository root .tflint.hcl. This matches the CI workflow
#   config resolution strategy. pre-commit cannot implement this due to
#   tool constraints and uses root config only.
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
#   0 on success or skip
#
# Usage:
#   main
#
#######################################
function main {
    command -v jq > /dev/null 2>&1 || exit 0
    command -v tflint > /dev/null 2>&1 || exit 0

    local root
    root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 0
    cd "$root" || exit 0

    HOOK_STATE_HASH=$(compute_state_hash)
    if is_blocked_state; then
        exit 0
    fi

    local dirs=()
    mapfile -t dirs < <(get_changed_dirs)

    if ((${#dirs[@]} == 0)); then
        exit 0
    fi

    local fails=0
    local output=""
    for dir in "${dirs[@]}"; do
        [[ -n $dir && -d $dir ]] || continue

        local config_arg=""
        if [[ -f "${dir}/.tflint.hcl" ]]; then
            # Absolute: tflint resolves a relative --config after --chdir
            config_arg="--config=$(cd "$dir" && pwd)/.tflint.hcl"
        elif [[ -f "${root}/.tflint.hcl" ]]; then
            config_arg="--config=${root}/.tflint.hcl"
        fi

        local -a config_args=()
        if [[ -n $config_arg ]]; then
            config_args=("$config_arg")
        fi

        tflint --init --chdir "$dir" "${config_args[@]}" > /dev/null 2>&1 || true
        local result
        result=$(tflint --fix --chdir "$dir" "${config_args[@]}" 2>&1) || {
            fails=$((fails + 1))
            output+="${result}"$'\n'
        }
    done

    if [[ $fails -gt 0 ]]; then
        report_failure "tflint found issues in Terraform code:
${output}"
    fi

    clear_blocked_state
}

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
    main "$@"
fi
