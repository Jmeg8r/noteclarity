---
change: 2026-12-23-p2-data-integrity
status: accepted
accepted_by: james
risk: high
note: accepted by James before any code commit, with rows for R1-R5. Reopened after Codex round 5 to move R4 and R5 (plugins) to the change 2026-12-23-p2-plugin-install. Rows map to spec R1-R3; E3 went with the plugin work; E1 finds the red commit by its subject (4442ac8)
---
# Evals: p2-data-integrity

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | R1-R3 | On the old behaviour, a named test fails for each of the three findings while a control passes | command | `bash docs/changes/2026-12-23-p2-data-integrity/check-red.sh` | 0 |
| E2 | R1-R3 | Links, hard links, tags and permissions survive a save; mixed endings ask first; replace stays in the selection | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/FileFidelityTests` | 0 |
| E4 | R1-R3 | The full suite passes | command | `bash Scripts/test.sh` | 0 |
| E5 | R2 | The real mixed-endings prompt names the file and the ending it will apply, and offers Cancel | james-check | - | screenshot in the PR |
| E6 | R1-R3 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
