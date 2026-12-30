---
change: 2026-12-29-text-fidelity-p2-06-07
status: accepted
accepted_by: james       # 2026-12-30, in conversation ("Accept evals")
risk: high
note: written 2026-12-30 before any code commit on this branch; rows map to the spec's acceptance checks A1 to A13; E1 finds the red commit by its subject; baseline is 210 tests on 56e9ee4
---
# Evals: text-fidelity-p2-06-07

Run from the repo root under bash. A `\|` is an escaped `|`.

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | R1 to R6 (A1 to A5, A9 to A12) | On the old behaviour the eight named tests fail while the three controls pass | command | `bash docs/changes/2026-12-29-text-fidelity-p2-06-07/check-red.sh` | 0 |
| E2 | R1 to R6 (A1 to A5, A9 to A12) | Every test of this change passes, and all twelve ran | command | `o="$(bash Scripts/test.sh -only-testing:NoteClarityTests/TextFidelityTests 2>&1)" && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -eq 12` | 0 |
| E3 | all (A6) | The full suite passes and runs at least 222 tests: the 210 on `56e9ee4` plus these twelve. A text match on the test log, so a tripwire: a removed test hidden by an added one would pass | command | `o="$(bash Scripts/test.sh 2>&1)" && n="$(printf '%s\n' "$o" \| sed -n 's/.*Executed \([0-9]*\) tests.*/\1/p' \| tail -1)" && test "$n" -ge 222` | 0 |
| E4 | R7 (A7) | The plugin contract check passes and neither declaration file changed | command | `bash Scripts/check-plugins.sh && test -z "$(git diff --name-only "$(git merge-base origin/main HEAD)" HEAD -- Plugins/noteclarity.d.ts BundledPlugins/noteclarity.d.ts)"` | 0 |
| E5 | R8 (A13) | The README names the downgrade case. A text match, so a tripwire: it finds the words, not whether the sentence is right, which the review reads | command | `grep -q 'BOM-less UTF-16' README.md` | 0 |
| E6 | R5 (A8) | A screenshot of the status bar menu with a BOM-less UTF-16 LE file open shows the four names and the tick on "UTF-16 LE (no BOM)" | james-check | - | image in a PR comment |
| E7 | all | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
