# Issue triage prompt rules

## Classification confidence

- Apply a type label (`bug`, `feature`, `question`, `documentation`) only when confident.
- Otherwise keep or apply `needs-triage` only and ask for the missing facts.

## Questions (no self-censorship)

- Put clarifying questions in **Issue comments**.
- Do **not** suppress, soften, or skip questions because they seem basic, repetitive, or “obvious.”
- Do **not** rely on AskUserQuestion or chat-only prompts for automation runs.
- Prefer a short numbered list of concrete questions over vague “please provide more info.”

## Comment history (new vs update)

Direct run: post comments only through `scripts/issue_comment.sh` (do not `gh api` PATCH Issue comments directly). In a message run, `message.md` in the message directory plays the same role: one comment per run, no PATCH. Use `create` on each FSM transition and on each re-triage after a human reply. Do **not** overwrite prior triage analysis so the thread keeps an audit trail.

| Situation                                                                | Action                                                                          |
| ------------------------------------------------------------------------ | ------------------------------------------------------------------------------- |
| First triage (`opened` / `reopened`)                                     | `scripts/issue_comment.sh create` (classification, analysis, questions)         |
| Transition to `triage:needs-info`                                        | `scripts/issue_comment.sh create` with the question list                        |
| Human reply while `triage:needs-info` (re-triage)                        | `scripts/issue_comment.sh create` citing the new facts and the updated decision |
| Transition to `triage:ready`                                             | `scripts/issue_comment.sh create` (ready rationale)                             |
| `human_retriage` or `triage:failed`                                      | `scripts/issue_comment.sh create` stating the new state                         |
| Same FSM state; only typo or wording fixes on the **latest bot** comment | `scripts/issue_comment.sh correct`                                              |

Do not collapse multiple FSM transitions into one edited comment. Do not update a human comment.

## Label guidance

A reader sees the label but not the rule behind it, so an Issue can wait without anyone knowing why. End every comment that leaves one of these labels on the Issue with one or two sentences: what the label means, what the reader does next, and what happens then. When the caller's instructions state who may act or how a follow-up starts, use those facts.

| Label left on the Issue    | Tell the reader                                                                                                          |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `triage:needs-info`        | Triage waits for the answers. Answer the questions in a comment on this Issue; triage then runs again                    |
| `triage:ready`             | Nothing is missing. A human requests a fix PR by adding the `autofix` label                                              |
| `triage:failed`            | Automation stops on this Issue. A human fixes the cause that the comment names, then removes the label                   |
| `needs-triage` (no others) | The type is unclear. Name the facts that would settle it, ask for them in a comment, and say how triage is started again |

Do not start github-issue-autofix yourself.

## Side effects

- Direct run: use `gh` for labels and comments. Message run: write `message.md` and `message_labels.json` only.
- Only allowlisted labels from `scripts/labels.json`, except `autofix`, which a human adds.
- No repository file edits, regardless of `agent_edit_allowed` (see SKILL.md Edit gate).
- Mentions / `@` triggers are out of scope.
