#!/bin/bash
#######################################
# Description: GitHub webhook event facts (who acted, what started the run) for shell scripts
#
# Usage: source /path/to/scripts/lib/github_event.sh
#
# Output:
# - None (library file, sourced by other scripts)
#
# Design Rules:
# - Reports facts only; whether an actor is trusted is decided by the caller's admission check
# - The repository owner is a separate fact, never mapped onto an author association
# - An event name that is not known is reported as webhook, the source with the strictest checks
#######################################

#######################################
# github_event_actor_json: Print the actor facts of an Issue event payload
#
# Description:
#   An issues payload carries no association for the sender, only for the comment author and the Issue
#   author. They are the sender on a comment and on opened/reopened; otherwise only when the sender wrote
#   the Issue. In every other case the association is empty (unknown).
#
# Globals:
#   None
#
# Arguments:
#   $1 - Event payload JSON
#
# Outputs:
#   {"login":S,"type":S,"association":S,"repository_owner":B} on stdout
#
# Returns:
#   0 on success, the jq status when the payload is not JSON
#
# Usage:
#   actor="$(github_event_actor_json "${event_json}")"
#
#######################################
function github_event_actor_json {
    jq -c '
        (.action // "") as $action | (.sender.login // "") as $sender |
        {
            login: $sender,
            type: (.sender.type // ""),
            association: (
                if .comment then (.comment.author_association // "")
                elif $action == "opened" or $action == "reopened" then (.issue.author_association // "")
                elif $sender != "" and $sender == (.issue.user.login // "") then (.issue.author_association // "")
                else "" end),
            repository_owner: ($sender != "" and $sender == (.repository.owner.login // ""))
        }' <<< "$1"
}

#######################################
# github_event_trigger_source: Print the trigger source of an event name
#
# Description:
#   workflow_dispatch and repository_dispatch need write access to the repository, so both are dispatch.
#
# Globals:
#   None
#
# Arguments:
#   $1 - Event name (GITHUB_EVENT_NAME; may be empty)
#
# Outputs:
#   schedule, dispatch or webhook on stdout
#
# Returns:
#   0 on success
#
# Usage:
#   source="$(github_event_trigger_source "${GITHUB_EVENT_NAME:-}")"
#
#######################################
function github_event_trigger_source {
    case "${1:-}" in
        schedule) printf 'schedule\n' ;;
        repository_dispatch | workflow_dispatch) printf 'dispatch\n' ;;
        *) printf 'webhook\n' ;;
    esac
}
