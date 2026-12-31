---
change: 2026-12-31-plugin-install-fail-closed
status: accepted
accepted_by: james       # 2026-12-31, in conversation ("Accept evals")
risk: medium
note: written 2026-12-31 before any code commit; rows map to the plan's Proof lines; E1 is pinned to 0fa9f23, where the suite has 258 tests and PluginInstallTests has 38
---
# Evals: plugin-install-fail-closed

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1 to R4) | With this branch's test file run against the source at `0fa9f23`, the six named tests fail at an assertion about behaviour and the five controls pass | command | `bash docs/changes/2026-12-31-plugin-install-fail-closed/check-red.sh` | 0 |
| E2 | P2 (R1 to R5) | Every test of the plugin install class passes, and at least 49 ran: 38 plus the eleven | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/PluginInstallTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 49` | 0 |
| E3 | P3 | The full suite passes and runs at least 269 tests: 258 plus the eleven. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 269` | 0 |
| E4 | P4 (R5) | The findings list marks P2-13 to P2-17, and the README says to move edited copies out. A text match, so a tripwire: the review reads whether the sentences are right | command | `for n in 13 14 15 16 17; do grep -Eq "P2-$n \(fixed by PR [0-9]+\)" docs/reviews/2026-12-22-adversarial-review.md \|\| exit 1; done; tr '\n' ' ' < README.md \| grep -q 'move any edited copies out of that folder'` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
