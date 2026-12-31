---
change: 2026-12-31-plugin-edit-on-close
status: accepted
accepted_by: james       # 2026-12-31, in conversation ("Accept evals")
risk: medium
note: written 2026-12-31 before any code commit; rows map to the plan's Proof lines; E1 is pinned to a1dd70d, where the suite has 280 tests
---
# Evals: plugin-edit-on-close

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1, R2) | With this branch's test file run against the source at `a1dd70d`, the three named tests fail at an assertion about behaviour and the three controls pass | command | `bash docs/changes/2026-12-31-plugin-edit-on-close/check-red.sh` | 0 |
| E2 | P2 (R1, R2) | Every test of the new class passes, and at least six ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/PluginEditOnCloseTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 6` | 0 |
| E3 | P3 | The full suite passes and runs at least 286 tests: 280 plus the six. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 286` | 0 |
| E4 | P4 | The findings list marks P2-30, and the README says that the tab stays open. A text match, so a tripwire: the review reads whether the sentences are right | command | `grep -Eq 'P2-30 \(fixed by PR [0-9]+\)' docs/reviews/2026-12-22-adversarial-review.md && tr '\n' ' ' < README.md \| grep -q 'the tab stays open and a message says why'` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
