---
change: 2026-12-23-p2-data-integrity
status: accepted
accepted_by: james
risk: high
note: written before any code commit; rows map to spec R1-R5; E1 finds the red commit by its subject
---
# Evals: p2-data-integrity

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | R1-R5 | On the old behaviour, a named test fails for each of the five findings while a control passes | command | `bash docs/changes/2026-12-23-p2-data-integrity/check-red.sh` | 0 |
| E2 | R1-R3 | Links, hard links, tags and permissions survive a save; mixed endings ask first; replace stays in the selection | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/FileFidelityTests` | 0 |
| E3 | R4, R5 | Case-variant IDs are refused; deleted plugins stay deleted; untouched copies update; edited copies are kept; no new permission is granted | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/PluginInstallTests` | 0 |
| E4 | R1-R5 | The full suite passes | command | `bash Scripts/test.sh` | 0 |
| E5 | R2 | The real mixed-endings prompt names the file and the ending it will apply, and offers Cancel | james-check | - | screenshot in the PR |
| E6 | R1-R5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
