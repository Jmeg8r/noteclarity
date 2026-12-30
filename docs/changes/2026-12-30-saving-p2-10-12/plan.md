---
change: 2026-12-30-saving-p2-10-12
status: accepted
track: T1
intent: ./intent.md
linear: APPS-92
---
# Plan: a close, a quit and a relaunch keep each tab with its own file

## Files that change
- `NoteClarity/App/AppState.swift`
  - `requestClose`, `closeOthers`, `handleTermination`: note which tabs are already marked as
    missing their file once, before the first question. A mark set while a question is open is
    behind it, so it does not count as told.
  - `save` takes `recreatesMissing`, false after such a question for a tab that was not in that
    set. Where it already looks whether the file is there, it then marks the tab, shows a message
    and returns false. An error finding out stops the save, as before.
  - `restoreSession`, the branch for entries without a draft: new `reopen` reads both
    `target`, the file stored for the tab, and `path`. The one with the recorded device and inode
    is taken, wherever it is. Only if there is none, a file with one name at the target's own path
    is taken. It says so when the name no longer leads to the file that was reopened. Entries
    without `target` or `disk` (older sessions) are read by name as before. The active tab is
    restored by document, not by position.
- `NoteClarity/UI/TabBarView.swift`: Copy Path and Reveal in Finder use `reportedPath`, which is
  the tab's own file when its name leads elsewhere.
- `NoteClarityTests/SavingQuestionTests.swift`: new, ten tests.
- `NoteClarityTests/SessionReopenTests.swift`: new, six tests from Codex rounds 1 and 2.
- `docs/changes/2026-12-23-p2-data-integrity/spec.md`: the promise about tags (R3).
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-10 to P2-12.
- `README.md`: the Session row says a tab reopens with its own file.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (six fail on behaviour, four controls pass)
2. The fix. → verify: the class, then the full suite
3. The documents. → verify: the text checks in evals.md
4. Pull request, forge gate, Codex.

## Risks
- A user who deletes a file on purpose and then closes with Save, before the app has marked the
  tab, is stopped once and has to save again. Accepted: the other mistake leaves two files.
- A tab whose link was redirected on purpose while the app was closed reopens with the old file.
  That is what a running tab does already, and a message says so.
- A file replaced at its own path while the app was closed is read as it is now, as before. If
  the new file also has another hard link (some backup tools make them), the tab is not reopened
  and a message says so; the user can open it by hand.

## Agent pattern
none

## Proof
- P1: the new tests that describe the findings fail on the code before the fix, on behaviour.
- P2: all ten new tests pass.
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
- After Codex round 1 on PR 36: restore also tries the opened name, refuses a different file with
  other hard links at the old path, reports a name that leads nowhere, and restores the active
  tab by document. Four tests in their own class cover these; the evals rows are unchanged, and
  E3 asks for at least 243 tests.
- R1 promises its message only while a main window is open (round 1, finding 3).
- After Codex round 2: the order in which restore accepted files let one tab take another's. It is
  now one rule over both places (recorded file first), instead of the first acceptable place. The
  check after a question moved into `save`, so one look decides. Copy Path and Reveal in Finder
  follow the tab's file.
