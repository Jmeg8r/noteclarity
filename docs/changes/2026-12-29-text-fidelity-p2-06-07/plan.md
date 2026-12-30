---
change: 2026-12-29-text-fidelity-p2-06-07
status: accepted
track: T2
intent: ./intent.md
linear: APPS-90
---
# Plan: fix P2-06 and P2-07

Inputs: `intent.md` and `spec.md` in this folder. Requirements R1 to R8 and checks A1 to A13
are the spec's.

## Files that change
- `NoteClarityTests/TextFidelityTests.swift` (new): every test of this change.
- `NoteClarity/Models/TextModel.swift`: two `FileEncoding` cases, four display names, the
  BOM-less branch of `decode`, `encodeExact`, and the list of encodings for new files.
- `NoteClarity/PluginSystem/PluginInstance.swift`: `setText`, `replaceSelection`, `insertAt`.
- `NoteClarity/UI/SettingsView.swift`: the default-encoding picker uses the new-file list.
- `README.md`: the sentence R8 asks for, in the session recovery paragraph.
- `docs/reviews/2026-12-22-adversarial-review.md`: P2-06 and P2-07 marked fixed by this PR.
- This folder: `check-red.sh`, `evals.md`, and any deviation noted here.

`AppState.swift` and `StatusBarView.swift` are in the intent's `touches:` in case a `switch`
needs a new case; the design expects no change to either.

## Order of work
1. James accepts `evals.md`.
2. Red commit, subject `test(text-fidelity): red`: add `TextFidelityTests.swift` only. It
   builds against today's API: the new cases are reached through their stored values
   (`FileEncoding(rawValue: "utf16leNoBOM")`), never by name. Tests, by spec check:
   - A1 `testPluginWritesLeaveNoCarriageReturnInTheBuffer`
   - A2 `testReplaceSelectionPutsTheCaretAfterTheNormalizedText`
   - A3 `testSaveAfterPluginInsertWritesOnlyTheDocumentsLineEnding`
   - A4 `testBOMlessUTF16FilesSaveUneditedWithIdenticalBytes`, and the control
     `testUTF16FilesWithAMarkSaveUneditedWithIdenticalBytes`
   - A5 `testUTF16EntriesHaveTheNamesInTheSpec`, and the control
     `testStoredEncodingValuesKeepTheirMeaning`
   - A9 `testASessionInTheCurrentFormatRestoresEveryEncoding` (control)
   - A10 `testBOMlessUTF16EncodingSurvivesSessionReloadAndSaveAs`
   - A11 `testChoosingAUTF16FormDecidesWhetherTheSaveWritesAMark`
   - A12 `testBOMlessUTF16DecodesAndEncodesToTheSameBytes`
   The file tests use a scratch folder and `AppState` as `FileFidelityTests` does; the plugin
   tests build a `PluginInstance` as `PluginLifecycleTests` does. Run `check-red.sh`: the
   eight red tests fail and the three controls pass.
3. Fix commit for line endings (R1 to R3): the three plugin writes normalize to LF, and
   `replaceSelection` takes the caret from the normalized text.
4. Fix commit for the byte-order mark (R4 to R6): the model change, the new-file list and
   the Settings picker. In the same commit add `testNewFileEncodingsAreTheFiveExistingOnes`
   (the rest of A5); it names the new list, so it cannot build before this commit and has
   no red run.
5. Docs commit: the README sentence (R8) and the findings list.
6. Run every row of `evals.md`, `bash Scripts/check-plugins.sh`, and take the A8 screenshot
   from a headless launch with `NOTECLARITY_SUPPORT_DIR` set to a scratch folder
   (`learnings/2026-07-20-headless-verification-of-a-gui-app.md`).
7. Push, open the PR with `forge-pr create`, post the test result and the screenshot, run
   the Codex review, and merge with `forge-pr merge` (the PR number, `--method merge`) once CI, the gate and
   Codex pass. Check the GitHub mirror build at the merge commit.

## Risks
- A test that cannot be made to fail on `56e9ee4` means the finding is not as read. Stop
  and report it; do not adjust the test until it fails.
- A session saved with a BOM-less UTF-16 tab is unreadable by older builds (spec C2).
  The tests use a scratch support folder, so the real session is never written.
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
- Normalizing inside `EditorController`. Its other callers already pass LF text, and the
  plugin boundary is where foreign text enters.
- An in-app notice for the downgrade case. James chose a README note (spec C2).
