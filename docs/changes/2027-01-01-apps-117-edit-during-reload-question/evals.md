---
change: 2027-01-01-apps-117-edit-during-reload-question
status: accepted
accepted_by: james       # 2027-01-01, in conversation ("Accept evals")
risk: medium
note: written 2027-01-01 before any code commit; rows map to the plan's Proof lines; E1 is pinned to de1c01a, where the suite has 295 tests
---
# Evals: apps-117-edit-during-reload-question

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1) | With this branch's test file run against the source at `de1c01a`, the three named tests fail at an assertion about behaviour and the three controls pass | command | `bash docs/changes/2027-01-01-apps-117-edit-during-reload-question/check-red.sh` | 0 |
| E2 | P2 (R1) | Every test of the new class passes, and at least six ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/EditDuringReloadQuestionTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 6` | 0 |
| E3 | P3 | The full suite passes and runs at least 301 tests: 295 plus the six. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 301` | 0 |
| E4 | P4 | The findings list marks P2-37 and lists P2-39. A text match, so a tripwire: the review reads whether the sentences are right | command | `grep -Eq 'P2-37 \(fixed by PR [0-9]+\)' docs/reviews/2026-12-22-adversarial-review.md && grep -q 'P2-39' docs/reviews/2026-12-22-adversarial-review.md` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
