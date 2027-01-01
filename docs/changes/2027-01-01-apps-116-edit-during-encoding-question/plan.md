---
change: 2027-01-01-apps-116-edit-during-encoding-question
status: accepted
track: T1
intent: ./intent.md
linear: APPS-116
---
# Plan: a save stops if the text changed while the encoding question was open

## Files that change
- `NoteClarity/App/AppState.swift`:
  - The encoding question becomes a replaceable property, `askUnencodableSave`, as
    `confirmMixedEndingsSave` and `askSaveBeforeClosing` already are, so that tests never open a
    modal window. `UnencodableSaveChoice` stops being private. No change in behaviour.
  - In `write`, after the answers "Convert to UTF-8" and "Save Lossy" and before anything is
    changed, the document's text is compared with the text taken at the start, by UTF-8 bytes. If
    they differ, `write` shows "“NAME” changed while the question was open. Nothing was saved." and
    returns false. The tab is already unsaved, because an edit marks it.
- `NoteClarityTests/EditDuringEncodingQuestionTests.swift`: new, six tests.
  - Fail before the fix: Convert after an edit; Save Lossy after an edit; closing a tab with the
    answer Save, then Convert after an edit. Each checks that the save reports failure, the tab is
    unsaved, the file holds its old bytes and the encoding is unchanged; the closing test checks that
    the tab is still open.
  - Controls, pass before and after: Convert without an edit writes UTF-8 and marks the tab saved;
    Save Lossy without an edit writes and marks the tab saved; Cancel writes nothing.
- `docs/changes/2027-01-01-apps-116-edit-during-encoding-question/check-red.sh`: runs the six tests
  against the seam commit.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-36.
- `README.md`: one sentence in the Encodings row.

## Order of work
1. The seam, as its own commit, with no change in behaviour. → verify: the full suite passes, 287 tests
2. The tests and `check-red.sh`, as their own commit. → verify: `check-red.sh` (three fail on
   behaviour, three controls pass, against the seam commit)
3. The fix. → verify: the class, then the full suite
4. The documents. → verify: the text check in evals.md
5. Pull request, forge gate, Codex (budget 8 rounds).

## Risks
- A plugin that changes the text every time the question is open makes every such save stop. Cancel
  and an ordinary edit are not affected, and the message says why.
- The message needs a main window, as the other save messages do.
- The comparison reads the whole text once more, only on saves that asked the question.
- The red tests cannot run on `0c8fc7b` itself, because the question cannot be answered there. They
  run on the seam commit, and `check-red.sh` checks that this commit differs from `0c8fc7b` only in
  `AppState.swift`.

## Agent pattern
none

## Proof
- P1: the tests that describe the finding fail on the seam commit, on behaviour, and the controls pass there.
- P2: all new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Write the new text.** "Convert to UTF-8" would fit any text, but "Save Lossy" was an answer about
  the characters the user saw; new text can lose other characters. One rule for both answers is
  simpler to state and to test.
- **Ask again with the new text.** A plugin that keeps changing the text would keep the question
  coming back.
- **Count edits instead of comparing text** (Codex's suggestion: the editor's generation, which goes
  up on every edit). A tab that is not shown has no editor and so no generation, and an editor can be
  made while the question is open. Comparing the text works in both cases, needs nothing new, and
  treats an edit that was undone as no change.
- **Drive the real alert from the tests.** The project's rule is that tests never open a modal window.
