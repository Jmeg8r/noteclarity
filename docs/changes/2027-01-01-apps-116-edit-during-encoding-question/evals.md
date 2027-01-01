---
change: 2027-01-01-apps-116-edit-during-encoding-question
status: accepted
accepted_by: james       # 2027-01-01, in conversation ("Accept evals"), first at 46bf342, again after E1 was reworded
risk: medium
note: written 2027-01-01 before any code commit; rows map to the plan's Proof lines; E1 runs against the seam commit, which does not exist yet, so its SHA is written in check-red.sh when that commit is made, and the script checks what lies between it and 0c8fc7b; E1 was reopened after Codex round 1 on PR 48, because the three documents of this change also differ from 0c8fc7b; the suite has 287 tests at 0c8fc7b
---
# Evals: apps-116-edit-during-encoding-question

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 (R1, R2) | With this branch's test file run against the seam commit, the three named tests fail at an assertion about behaviour and the three controls pass; the seam commit changes only `NoteClarity/App/AppState.swift` against its parent, and that parent differs from `0c8fc7b` only in this change's intent.md, plan.md and evals.md | command | `bash docs/changes/2027-01-01-apps-116-edit-during-encoding-question/check-red.sh` | 0 |
| E2 | P2 (R1, R2) | Every test of the new class passes, and at least six ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/EditDuringEncodingQuestionTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 6` | 0 |
| E3 | P3 | The full suite passes and runs at least 293 tests: 287 plus the six. A count, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 293` | 0 |
| E4 | P4 | The findings list marks P2-36, and the README says that nothing is saved. A text match, so a tripwire: the review reads whether the sentences are right | command | `grep -Eq 'P2-36 \(fixed by PR [0-9]+\)' docs/reviews/2026-12-22-adversarial-review.md && tr '\n' ' ' < README.md \| grep -q 'changed while the question was open, nothing is saved'` | 0 |
| E5 | P5 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
