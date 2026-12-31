---
change: 2026-12-30-reopen-own-file
status: accepted
accepted_by: james       # 2026-12-30, in conversation ("Accept evals")
risk: medium
note: written 2026-12-30 before any code commit; rows map to the plan's Proof lines; E1 is pinned to c655974, where the suite has 238 tests
---
# Evals: reopen-own-file

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1 to R4) | With this branch's test file run against the source at `c655974`, the seven named tests fail at an assertion about behaviour and the five controls pass | command | `bash docs/changes/2026-12-30-reopen-own-file/check-red.sh` | 0 |
| E2 | P2 (R1 to R5) | Every test of the new class passes, and all twelve ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/SessionReopenTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -eq 12` | 0 |
| E3 | P3 | The full suite passes and runs at least 250 tests: 238 plus the twelve. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 250` | 0 |
| E4 | P4 | The findings list marks P2-11, and the README's Session row says a tab comes back with the file it had. A text match, so a tripwire: the review reads whether the sentences are right | command | `grep -Eq 'P2-11 \(fixed by PR [0-9]+\)' docs/reviews/2026-12-22-adversarial-review.md && grep -Eq '^\| Session \|.*comes back with the file it had' README.md` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
