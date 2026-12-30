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
risk_reason: "A save can recreate a file at a name the user just moved it from, which leaves two files and the moved one out of date."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/SavingQuestionTests.swift
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-23-p2-data-integrity/spec.md
  - docs/changes/2026-12-30-saving-p2-10-12/
---
# Intent: a close or a quit does not recreate a file that was moved away

Source: findings P2-10 and P2-12 in `docs/reviews/2026-12-22-adversarial-review.md`, left open
by PR 28 (James, 2026-12-30: "Start APPS-92"). P2-11 was part of this change until Codex round 3;
James then chose "Split P2-11 out", and it is now APPS-104.

## Problem
1. **P2-10** A file is moved or renamed while the close or quit question is open. Choosing Save
   writes a new file at the old name. The moved file keeps the old text, so the user has two
   files and the one they moved is out of date.
2. **P2-12** The spec of `2026-12-23-p2-data-integrity` says a save does not write over a file
   whose tags differ from what was last read. A tag or access rule added while a question is
   open does not stop the save.

Reproduced on `main` at `6abb483` with tests: P2-10 for close, close others and quit. For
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
- **R2** Moved to APPS-104 with P2-11. The number is not used again.
- **R3** The earlier spec says what the app does with tags and access lists: they are kept, and
  adding one before the write starts does not stop the save, unless an access rule takes away
  what the save needs.

## Not in this change
- P2-11: which file a tab reopens with after the app was closed (APPS-104).
- A plain Save (not from a question) still recreates a missing file at once. That is promised by
  R1 of `2026-12-23-p2-data-integrity`.
- Finding where a moved file went. The message leaves that to the user.
- What another program does between the check after the question and the write.
- P2-18 to P2-20 (questions during Save As), which wait for a design decision in APPS-93.
