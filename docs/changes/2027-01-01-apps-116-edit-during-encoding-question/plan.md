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
    returns false. It does not touch the unsaved mark: an edit has set it already.
- `NoteClarityTests/EditDuringEncodingQuestionTests.swift`: new, eight tests.
  - Fail before the fix: Convert after an edit; Save Lossy after an edit; closing a tab with the
    answer Save, then Convert after an edit. Each checks that the tab is unsaved, the file holds its
    old bytes and the encoding is unchanged. The two direct saves also check that the save reports
    failure and that the message is new; the closing test checks that the tab is still open.
  - A seventh test, not in `check-red.sh`: the text changes only from a composed to a decomposed
    "é", which Swift's string comparison calls equal, and the save still stops.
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
  run on the seam commit. `check-red.sh` checks that this commit changes only `AppState.swift`
  against its parent, and that the parent differs from `0c8fc7b` only in this change's intent.md,
  plan.md and evals.md.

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
  up on every edit). A restored tab may not have an editor yet, and so no generation, and an editor
  can be made later, also while the question is open. Comparing the text works in both cases, needs
  nothing new, and treats an edit that was undone as no change.
- **Drive the real alert from the tests.** The project's rule is that tests never open a modal window.

## Deviations
From Codex round 1 on PR 48:
- **R1 said the tab stays unsaved.** A reload accepted during the question can mark it saved, and
  a save that the new check stops does not change the mark. R1 now says the save does not mark the tab as saved.
- **The README sentence covered Cancel, an undone edit and a closed window.** It is narrowed.
- **E1 said the seam commit differs from `0c8fc7b` only in `AppState.swift`.** The three documents
  of this change differ too. The row was reopened and reworded, and `check-red.sh` checks both steps.
- **Two tests lacked assertions the plan named.** Added, and the plan says what each test checks.
- The tests look only at new messages, check that the edit in the question took place, state the
  lossy bytes themselves, and a seventh test covers the byte comparison.

From Codex round 2 on PR 48:
- **The excluded reload was described too firmly.** See round 3.
- The test helper checks the text it sets by bytes, so the seventh test knows its starting text.
- Not taken (P3): the tests do not put back the recent-files list or the Find scope, as
  `SavingQuestionTests` does not either. They run on the scratch profile.

From Codex round 3 on PR 48:
- **The sentence about the excluded reload was still too wide.** Two rounds corrected it and each
  left a case out. The case is not part of this change, so intent.md now only names it and says
  nothing about what the app does then.
- An eighth test, not in `check-red.sh`: Cancel after an edit stops the save without the new message.
