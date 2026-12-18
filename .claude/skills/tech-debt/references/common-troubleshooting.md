# Troubleshooting

- **`skip` true or empty `signals` and `hotspots`:** [SKILL.md Error Handling](../SKILL.md#error-handling); do not create `agent_report_file`.
- **Detect `warnings[]` present:** Pass through in Summary; continue classifying available signals.
- **`previous_report` missing:** [SKILL.md Error Handling](../SKILL.md#error-handling).
- **Evidence path unreadable:** Classify item as Watch with reason; continue other signals.
- **Critical + High-Priority exceed 25:** SCOPE-01 in [common-checklist.md](common-checklist.md).
