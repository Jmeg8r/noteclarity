---
change: 2026-12-31-session-file-unreadable
status: draft            # reopened 2026-12-31 after Codex round 3: James chose "Split drafts out"
accepted_by:             # the first version was accepted 2026-12-31 (b186141)
risk: medium
note: E1 to E3 no longer cover R2, and E6 is new; rows map to the plan's Proof lines; E1 is pinned to 5a072b5, where the suite has 274 tests
---
# Evals: session-file-unreadable

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1) | With this branch's test file run against the source at `5a072b5`, the three named tests fail at an assertion about behaviour and the two controls pass | command | `bash docs/changes/2026-12-31-session-file-unreadable/check-red.sh` | 0 |
| E2 | P2 (R1) | Every test of the new class passes, and at least six ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/SessionFileTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 6` | 0 |
| E3 | P3 | The full suite passes and runs at least 280 tests: 274 plus the six. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 280` | 0 |
| E4 | P4 | The findings list marks P2-31, and the README's recovery paragraph names a session that cannot be looked at. A text match, so a tripwire: the review reads whether the sentences are right | command | `grep -Eq 'P2-31 \(fixed by PR [0-9]+\)' docs/reviews/2026-12-22-adversarial-review.md && tr '\n' ' ' < README.md \| grep -q 'cannot be looked at, read or preserved'` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
| E6 | P6 | Saving the session, drafts included, is the same code as at `5a072b5`: `saveSession` is identical, line for line | command | `f() { sed -n '/^    func saveSession() {$/,/^    }$/p'; } && a="$(git show 5a072b5:NoteClarity/App/AppState.swift \| f)" && b="$(f < NoteClarity/App/AppState.swift)" && test "$(printf '%s\n' "$a" \| wc -l)" -gt 50 && test "$a" = "$b"` | 0 |
