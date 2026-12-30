---
change: 2026-12-30-saving-p2-10-12
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-92
source: conversation
build: done
risk: medium
risk_reason: "A save can recreate a file at a name the user just moved it from, and a reopened tab can become a different file, so the next edit and save go to a file the user did not choose."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarity/UI/TabBarView.swift
  - NoteClarityTests/SavingQuestionTests.swift
  - NoteClarityTests/SessionReopenTests.swift
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-23-p2-data-integrity/spec.md
  - docs/changes/2026-12-30-saving-p2-10-12/
---
# Intent: a close, a quit and a relaunch keep each tab with its own file

Source: findings P2-10 to P2-12 in `docs/reviews/2026-12-22-adversarial-review.md`, left open
by PR 28 (James, 2026-12-30: "Start APPS-92").

## Problem
1. **P2-10** A file is moved or renamed while the close or quit question is open. Choosing Save
   writes a new file at the old name. The moved file keeps the old text, so the user has two
   files and the one they moved is out of date.
2. **P2-11** A tab without unsaved edits is reopened by its name. If the name is a link that was
   redirected while the app was closed, or has itself become a link, the tab shows the other
   file, and the next edit is saved into it.
3. **P2-12** The spec of `2026-12-23-p2-data-integrity` says a save does not write over a file
   whose tags differ from what was last read. A tag or access rule added while a question is
   open does not stop the save.

Reproduced on `main` at `6abb483` with tests: P2-10 for close, close others and quit; P2-11 for a
redirected link, a redirected link whose old target is gone, and a path that became a link. For
P2-12 the test showed no loss: a tag and an access rule added during the mixed-endings question
were both on the file after the save, for a replaced file and for one rewritten in place. The
save copies them from the file as it is at the write, or leaves them where they are.

## Proposed outcome
- **R1** Save, chosen in a close or quit question, does not recreate a file that is gone unless
  the tab was already marked as missing its file before the first question. The tab stays open and
  unsaved and a quit stops. Saving again recreates the file. A message says why, while a main
  window is open. When closing the last window started the quit, there is no window to show it
  in, so the next quit can recreate the file without the user having read it. (James ruled the
  same way for another message on 2026-12-30, `2026-12-29-text-fidelity-p2-06-07`, C10.)
- **R2** A tab without unsaved edits reopens with the file it had, looked for by device
  and inode at its path and under the name it was opened with. If it is at neither, a file saved
  anew at that path is taken, unless it has other hard links, which is the rule for an open tab
  too. Otherwise the tab is not reopened and a message says so. Sessions that did not record the
  file and its version reopen by name, as before.
- **R3** The earlier spec says what the app does with tags and access lists: they are kept, and
  adding one before the write starts does not stop the save, unless an access rule takes away
  what the save needs.

## Not in this change
- A plain Save (not from a question) still recreates a missing file at once. That is promised by
  R1 of `2026-12-23-p2-data-integrity`.
- Finding where a moved file went. The message leaves that to the user.
- What another program does between the check after the question and the write.
- P2-18 to P2-20 (questions during Save As), which wait for a design decision in APPS-93.
