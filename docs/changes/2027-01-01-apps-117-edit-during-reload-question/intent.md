---
change: 2027-01-01-apps-117-edit-during-reload-question
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-117
source: linear
build: done
risk: medium
risk_reason: "Decides whether a tab counts as saved after a reload; when wrong, text that is only in the tab is lost when the tab closes."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/EditDuringReloadQuestionTests.swift
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2027-01-01-apps-117-edit-during-reload-question/
---
# Intent: a reload does not mark a tab as saved while it holds text that is not in the file

Source: finding P2-37 in `docs/reviews/2026-12-22-adversarial-review.md`, Linear APPS-117 (James,
2027-01-01: "continue", after my suggestion of APPS-117; and "Keep the edit", after Codex round 4 on
PR 49).

## Problem
When a file changed outside the app, `handleExternalChange` in `AppState.swift` compares the tab's
text with the file's text, and then may ask whether to reload. Asking makes the tab active, which
sends `document.opened` to plugins, and the question is a modal window. A plugin can change the text
at either moment. If the texts were the same at the comparison, because only the encoding or the
line endings differed, the answer Reload leaves the tab's text alone and marks the tab as saved.
The tab then holds text that is not in the file and counts as saved. If it is closed, no question is
asked and that text is gone.

Reproduced with the red tests of this change on `de1c01a`, which change the text inside the question.

## Proposed outcome
- **R1** When the answer Reload is applied and the texts were the same at the first comparison, the
  tab's text is compared again, by UTF-8 bytes, with the text of the file version the question was
  about. If it differs, the tab counts as unsaved. Its text is left alone, as before this change,
  and the encoding and the line endings are set as before this change.
- **R2** If the texts differed at the first comparison, Reload does what it did before this change.

## Not in this change
- Putting the file's text back in the case of R1. (Tried first; see plan.md, Deviations.)
- Telling the user, in the question or afterwards, about an edit made after the question was built.
- The answer Keep Mine.
- A reload that is applied without a question.
- P2-35, P2-38, P2-39 and P2-40.
