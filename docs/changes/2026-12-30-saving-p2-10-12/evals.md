---
change: 2026-12-30-saving-p2-10-12
status: accepted
accepted_by: james       # 2026-12-30, in conversation ("Accept evals"), for the rows without P2-11
risk: medium
note: written 2026-12-30 before any code commit; rows map to the plan's Proof lines; E1 is pinned to 6abb483, where the suite has 233 tests; reopened 2026-12-30 after Codex round 3, because James chose to split P2-11 out ("Split P2-11 out"), so the rows cover P2-10 (R1) and P2-12 (R3) only
---
# Evals: saving-p2-10-12

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1) | With this branch's test file run against the source at `6abb483`, the three named tests fail at an assertion about behaviour and the two controls pass | command | `bash docs/changes/2026-12-30-saving-p2-10-12/check-red.sh` | 0 |
| E2 | P2 (R1, R3) | Every test of the new class passes, and all five ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/SavingQuestionTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -eq 5` | 0 |
| E3 | P3 | The full suite passes and runs at least 238 tests: 233 plus the five. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 238` | 0 |
| E4 | P4 (R3) | The findings list marks P2-10 and P2-12 and still lists P2-11 as open, and the earlier spec no longer promises to stop a save over a tag. A text match, so a tripwire: the review reads whether the sentences are right | command | `f=docs/reviews/2026-12-22-adversarial-review.md && s=docs/changes/2026-12-23-p2-data-integrity/spec.md && grep -Eq 'P2-10 \(fixed by PR [0-9]+\)' $f && grep -q 'P2-11 Restoring a session' $f && grep -Eq 'P2-12 \(answered in the spec by PR [0-9]+\)' $f && ! grep -q '^tags differ from what the document last read' $s` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
