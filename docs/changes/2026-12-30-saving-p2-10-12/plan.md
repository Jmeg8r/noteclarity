---
change: 2026-12-30-saving-p2-10-12
status: accepted
track: T1
intent: ./intent.md
linear: APPS-92
---
# Plan: a close or a quit does not recreate a file that was moved away

## Files that change
- `NoteClarity/App/AppState.swift`
  - `requestClose`, `closeOthers`, `handleTermination`: note which tabs are already marked as
    missing their file once, before the first question. A mark set while a question is open is
    behind it, so it does not count as told.
  - `save` takes `recreatesMissing`, false after such a question for a tab that was not in that
    set. Where it already looks whether the file is there, it then marks the tab, shows a message
    and returns false. An error finding out stops the save, as before.
- `NoteClarityTests/SavingQuestionTests.swift`: new, five tests.
- `docs/changes/2026-12-23-p2-data-integrity/spec.md`: the promise about tags (R3).
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-10 and P2-12.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (three fail on behaviour, two controls pass)
2. The fix. → verify: the class, then the full suite
3. The documents. → verify: the text checks in evals.md
4. Pull request, forge gate, Codex.

## Risks
- A user who deletes a file on purpose and then closes with Save, before the app has marked the
  tab, is stopped once and has to save again. Accepted: the other mistake leaves two files.

## Agent pattern
none

## Proof
- P1: the new tests that describe the findings fail on the code before the fix, on behaviour.
- P2: all five new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the documents say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Stop the save when a tag or access rule changed (P2-12 as code).** It would need the file's
  change time stored before each question and compared at the write. Nothing is lost today, and a
  Finder tag would make saves fail.
- **Follow the moved file.** The app would have to ask the system where an open file went. New
  machinery for a rare case.
- **Refuse in every save, not only after a question.** It would break the promise that a plain
  Save recreates a missing file.

## Deviations
- R1 promises its message only while a main window is open (round 1, finding 3).
- After Codex round 2 the check after a question moved into `save`, so one look at the file
  decides both whether it is there and whether to write.
- After Codex round 3 James split P2-11 out ("Split P2-11 out"). Each round had found new defects
  in the rule for reopening tabs. That work was taken out again here and is kept on
  `fix/session-reopen-p2-11` (APPS-104). The evals were reopened and accepted again without it.
- Also after round 3: the Close Others test checks that the refused tab stays open, unsaved and
  marked as missing, and the tag test uses a Finder tag instead of a made-up attribute.
