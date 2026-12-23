---
change: 2026-12-23-p2-plugin-install
status: accepted
accepted_by: james
risk: high
note: written before any code commit on this branch; rows map to spec R1 and R2; E1 finds the red commit by its subject. E2 was E3 of 2026-12-23-p2-data-integrity, which James accepted.
---
# Evals: p2-plugin-install

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | R1, R2 | On the old behaviour, a named test fails for each of the two findings while a control passes | command | `bash docs/changes/2026-12-23-p2-plugin-install/check-red.sh` | 0 |
| E2 | R1, R2 | Case-variant IDs are refused; deleted plugins stay deleted; untouched copies update; edited copies are kept; no new permission is granted | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/PluginInstallTests` | 0 |
| E3 | R1, R2 | A test named for each of Codex round 5 findings 7, 8 and 9 exists and passes: an ID stays reserved when its manifest does not decode; a record failure enables and grants nothing; a record failure overwrites no existing copy | command | `bash docs/changes/2026-12-23-p2-plugin-install/check-round5.sh` | 0 |
| E4 | R1, R2 | The full suite passes | command | `bash Scripts/test.sh` | 0 |
| E5 | R1, R2 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
