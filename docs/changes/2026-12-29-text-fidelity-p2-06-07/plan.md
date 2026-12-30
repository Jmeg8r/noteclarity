---
change: 2026-12-29-text-fidelity-p2-06-07
status: accepted
track: T2
intent: ./intent.md
linear: APPS-90
---
# Plan: fix P2-06 and P2-07

Inputs: `intent.md` and `spec.md` in this folder. Requirements R1 to R9 and checks A1 to A15
are the spec's.

## Files that change
- `NoteClarityTests/TextFidelityTests.swift` (new): thirteen tests. It uses only API that
  exists on `8432bf3`, so the red check can run it against that commit.
- `NoteClarityTests/TextModelTests.swift`: three assertions that expected the marked
  encoding for a BOM-less file now expect the BOM-less one, and the test of the new-file
  list is added here because it names API the fix adds.
- `NoteClarity/Models/TextModel.swift`: two `FileEncoding` cases, four display names, the
  BOM-less branch of `decode`, `encodeExact`, the list for new files, the marked form of a
  BOM-less case, and the two directions of the session form.
- `NoteClarity/PluginSystem/PluginInstance.swift`: `setText`, `replaceSelection`, `insertAt`.
- `NoteClarity/App/AppState.swift`: the save check in `write` (R9); `SessionDoc.noBOM` and
  its use in `saveSession` and `restoreSession` (R8).
- `NoteClarity/UI/SettingsView.swift`: the default-encoding picker uses the new-file list.
- `NoteClarity/Editor/EditorController.swift`, `NoteClarity/Highlighting/LanguageRules.swift`:
  the three line-counting searches compare literally (added after Codex round 4).
- `NoteClarityTests/IntegrityRegressionTests.swift`: the line-counting regression test.
- `README.md`: the encodings row and one sentence on R9.
- `docs/reviews/2026-12-22-adversarial-review.md`: P2-06 and P2-07 marked fixed by PR 33;
  the two older gaps Codex reported on PR 33 added as open (spec C9).
- This folder: `check-red.sh`, `evals.md`, and the deviations below.

## Order of work
1. James accepts `evals.md` (first on 2026-12-30; again after the reopen below).
2. Red commit `0aff54c`: the first version of the tests. Kept as history.
3. Fix commits for line endings (R1 to R3) and for the byte-order mark (R4 to R6),
   then PR 33 and Codex round 1, which failed with five P2s (comment 43508 on the PR).
4. After round 1: revise the spec (C2, C8, C9, R6, R8, R9), reopen `evals.md`, and have
   James accept it again before any further code commit.
5. Rewrite the tests to the thirteen named in `check-red.sh`, then commit the session form
   (R8), the save check (R9), and the docs.
6. Run every row of `evals.md` and post the results on the PR.
7. The A8 screenshot is taken by James from a dev build launched with a scratch
   `NOTECLARITY_SUPPORT_DIR`, a `NOTECLARITY_UPDATE_API` that is not the live one, and the
   per-run bundle id `Scripts/test.sh` builds with.
8. Codex review; merge with `forge-pr merge` (the PR number, `--method merge`) once CI, the
   gate and Codex pass. Check the GitHub mirror build at the merge commit.

## Risks
- A test that cannot be made to fail on `8432bf3` means the finding is not as read. Stop
  and report it; do not adjust the test until it fails.
- The tests use the test host's own support folder, so the real session is never written.
- The save check runs the detector on every BOM-less UTF-16 save; its cost is linear in
  the file's size.
- The renamed labels appear in two toasts that print the encoding's name. They follow the
  model's names with no further change.
- Review rounds that keep finding new P2s: the change is small and in model code, so stop
  at the round budget and ask, as `ironclad-loop.md` section 9 says.

## Agent pattern
none

## Proof
The rows of `evals.md`: the red check, the new test class, the full suite with its count,
the plugin contract check, the README sentence, the screenshot, and the Codex review.

## Options not taken
- A separate "no BOM" flag on the document. James chose new encoding values (spec C1).
- Normalizing inside `EditorController`. That would also cover Find and Replace, which is
  an older gap left open as P2-21 (spec C9); this change is the three plugin writes.
- A warning about older builds, in the app or the README. The session file stays readable
  by them instead (spec C2).
- Remembering the encoding across reload and restore, as Codex suggested for its round 1
  finding. James chose the check at the save (spec C8).

## Deviations
- The red check no longer finds a red commit by its subject. It runs the test file of the
  PR head against the source at `8432bf3`. Two tests of the first version failed at their
  first line, before the behaviour they name (Codex round 1), and the tests had to change
  after the fixes were committed, so no single red commit could hold them.
- A README warning about older builds (first R8) is dropped: the session file stays
  readable by them (spec C2).
- Codex round 5 asked for a translation of positions saved by earlier builds and for a
  notice that works without a window. Neither is built: James chose on 2026-12-30 to
  narrow R9 and to record both as limits (spec C10, C11; findings P2-23, P2-24).
