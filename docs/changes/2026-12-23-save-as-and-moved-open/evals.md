---
change: 2026-12-23-save-as-and-moved-open
status: accepted
accepted_by: james
risk: high
note: written before any code commit on this branch; rows map to plan.md Proof; E1 finds the red commit by its subject
---
# Evals: save-as-and-moved-open

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P2-08, P2-09 | On the old behaviour the three named tests fail while a control passes | command | `bash docs/changes/2026-12-23-save-as-and-moved-open/check-red.sh` | 0 |
| E2 | P2-08, P2-09 | A failed Save As still asks about mixed endings on the next Save; a moved file's tab follows it or is not shown; the earlier link and tab-ownership tests still pass | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/FileFidelityTests` | 0 |
| E3 | P2-08, P2-09 | The full suite passes | command | `bash Scripts/test.sh` | 0 |
| E4 | P2-08, P2-09 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
