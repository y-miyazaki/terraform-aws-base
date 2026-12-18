# Troubleshooting

- **`skip` true, empty `commits` and `releases`, or `changelog_exists` false with edits allowed:** [SKILL.md Error Handling](../SKILL.md#error-handling).
- **`changelog_exists` false and `agent_edit_allowed` is `false`:** Survey only — note that template creation requires a request that asks for changes (for example "fix" or "update the changelog") or `agent_edit_allowed: true`.
- **Malformed existing changelog:** See Error handling in [common-checklist.md](common-checklist.md); fix only when edits are allowed.
- **Missing `repository_url` or `compare_url`:** Omit links per LINK-01 in [common-checklist.md](common-checklist.md); use subject-only bullets.
