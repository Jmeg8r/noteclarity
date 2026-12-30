---
change: 2026-12-30-buffer-lf-only
status: accepted
accepted_by: james       # 2026-12-30, in conversation ("Accept evals"), after the reopen
risk: medium
note: written 2026-12-30 after plan.md; rows map to the plan's Proof lines P1 to P7; E1 is pinned to e64f8c1, where 227 tests ran on the same code (PR 33 head 2da63aa); first accepted by James 2026-12-30 ("Accept evals"); reopened the same day after Codex round 2 on PR 34 and James's decision to guard the save, which adds one test (E1, E2 and E3 change)
---
# Evals: buffer-lf-only

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | P1 | With this branch's test file run against the source at `e64f8c1`, the eight named tests fail at an assertion about behaviour and the four controls pass | command | `bash docs/changes/2026-12-30-buffer-lf-only/check-red.sh` | 0 |
| E2 | P2 | Every test of the new class passes, and all twelve ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/BufferLFTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -eq 12` | 0 |
| E3 | P3 | The full suite passes and runs at least 240 tests: 227 plus the twelve and the one in `TextModelTests`. A text match on the test log, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 240` | 0 |
| E4 | P4 | The plugin contract check passes and neither declaration file changed | command | `bash Scripts/check-plugins.sh && b="$(git merge-base origin/main HEAD)" && test -n "$b" && git diff --quiet "$b" HEAD -- Plugins/noteclarity.d.ts BundledPlugins/noteclarity.d.ts` | 0 |
| E5 | P5 | The findings list marks the three findings fixed. A text match, so a tripwire: it finds the marks, not whether the entries are right, which the review reads | command | `f=docs/reviews/2026-12-22-adversarial-review.md && grep -q 'P2-21 (fixed by PR' $f && grep -q 'P2-22 (fixed by PR' $f && grep -q 'P2-25 (fixed by PR' $f` | 0 |
| E6 | P6 | The app still has exactly three places that write the editor's text directly, the three the plan converts. A text match, so a tripwire: a writer spelled another way would pass | command | `test "$(grep -rnE 'textStorage\?\.replaceCharacters\|\.string = ' NoteClarity --include='*.swift' \| wc -l \| tr -d ' ')" -eq 3` | 0 |
| E7 | all | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
