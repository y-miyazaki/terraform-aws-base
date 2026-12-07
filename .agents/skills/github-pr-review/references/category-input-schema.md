# Detect JSON schema

The skill detect script (`scripts/detect_pr_review.sh`) emits one JSON object with mechanical facts only; it never states findings:

```json
{
  "status": "ok",
  "skip": false,
  "message": "",
  "result": {
    "handoff_key": "entity:pr:5",
    "entity": { "kind": "pr" },
    "pr_number": 5,
    "base_sha": "<base commit>",
    "head_sha": "<head commit>",
    "changed_files": ["path/a.sh"],
    "report_path": ".loop-review/pr-5.json",
    "event_name": "pull_request",
    "event_action": "opened",
    "force": false,
    "gate": {
      "entity": { "kind": "pr", "number": 5, "state": "open" },
      "pr_scope": { "isCrossRepository": false, "isDraft": false, "title": "Fix parser", "labels": [{ "name": "bug" }], "author": { "login": "alice", "is_bot": false } },
      "dedupe": { "reviewed": false }
    }
  },
  "verifier_context": "PR #5 base <sha> head <sha> files: 1"
}
```

- `skip` is always `false` here: the script reports facts and never decides whether a review is due. A caller's admission step decides from `result.gate` (a fork or unknown head, a draft, excluded labels, a bot author, an existing review with this skill's marker); a refused run never reaches the agent.
- `result.gate.entity` holds facts for the caller's admission step: `state` is present only when known.
- `result.gate.pr_scope` holds the PR facts in `gh pr view` shape (`isCrossRepository`, `isDraft`, `title`, `labels[].name`, `author.login`, `author.is_bot`) for the caller's scope rules. `isCrossRepository` is `true` when the head is in another repository, `false` in the same repository, and `null` when it is unknown (the caller refuses a fork or unknown head). `result.gate.dedupe.reviewed` is `true` when a Bot-authored review carries this skill's marker; it is absent when `PR_FORCE` is `true` (no reviews are gathered).
- `result.base_sha` and `result.head_sha` pin the review to commits: read rules at the base commit and cite lines at the head commit.
- `result.changed_files` is the scope of the review.
- `result.report_path` is the path to write the report JSON to when `agent_edit_allowed` is `true`.
- `result.force` is `true` when the caller asked for a re-review despite an existing review marker.
- `status: "error"` is fatal (the script fails closed when it cannot obtain a required fact): stop and report the error text.
- `verifier_context` is a one-line markdown string for a verifying step (when the caller runs one).
