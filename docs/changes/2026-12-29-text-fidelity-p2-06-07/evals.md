---
change: 2026-12-29-text-fidelity-p2-06-07
status: accepted
accepted_by: james       # 2026-12-30, in conversation ("Accept evals"), after the reopen
risk: high
note: first accepted by James 2026-12-30 ("Accept evals"); reopened the same day after Codex round 1 on PR 33 changed the design (spec C2, C8) and found two red tests failing in setup; rows map to the spec's acceptance checks A1 to A15; E1 is pinned to 8432bf3, where 210 tests pass
---
# Evals: text-fidelity-p2-06-07

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | R1 to R6, R8, R9 (A1 to A5, A9 to A12, A14, A15) | With this branch's test file run against the source at `8432bf3`, the nine named tests fail at an assertion about behaviour and the four controls pass | command | `bash docs/changes/2026-12-29-text-fidelity-p2-06-07/check-red.sh` | 0 |
| E2 | R1 to R6, R8, R9 (A1 to A5, A9 to A12, A14, A15) | Every test of the new class passes, and all thirteen ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/TextFidelityTests 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -eq 13` | 0 |
| E3 | all (A6) | The full suite passes and runs at least 224 tests: the 210 on `8432bf3` plus fourteen. A text match on the test log, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && printf '%s\n' "$o" \| grep -q '\*\* TEST SUCCEEDED \*\*' && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 224` | 0 |
| E4 | R7 (A7) | The plugin contract check passes and neither declaration file changed | command | `bash Scripts/check-plugins.sh && b="$(git merge-base origin/main HEAD)" && test -n "$b" && git diff --quiet "$b" HEAD -- Plugins/noteclarity.d.ts BundledPlugins/noteclarity.d.ts` | 0 |
| E5 | R9 (A13) | The README says when a file gains a mark. A text match, so a tripwire: it finds the words, not whether the sentence is right, which the review reads | command | `grep -q 'could not be recognised' README.md` | 0 |
| E6 | R5 (A8) | A screenshot of the status bar menu with a BOM-less UTF-16 LE file open shows the four names and the tick on "UTF-16 LE (no BOM)" | james-check | - | image in a PR comment, taken by James |
| E7 | all | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
