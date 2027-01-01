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
# Intent: a reload replaces the text if it differs when the reload is applied

Source: finding P2-37 in `docs/reviews/2026-12-22-adversarial-review.md`, Linear APPS-117 (James,
2027-01-01: "continue", after my suggestion of APPS-117).

## Problem
When a file changed outside the app, `handleExternalChange` in `AppState.swift` compares the tab's
text with the file's text, and then may ask whether to reload. Asking makes the tab active, which
sends `document.opened` to plugins, and the question is a modal window. A plugin can change the text
at either moment. If the texts were the same at the comparison, because only the encoding or the
line endings differed, the answer Reload leaves the tab's text alone and marks the tab as saved.
The tab then holds text that is not in the file and counts as saved. If it is closed, no question is
asked and that text is gone.

Read in the code at `de1c01a`. Not reproduced yet; the question can be answered in tests
(`askReload`), so the red tests of this change reproduce it.

## Proposed outcome
- **R1** When the answer Reload is applied, the tab's text is compared again, by UTF-8 bytes, with
  the text of the file version the question was about, and is replaced by it if it differs. The
  encoding, the line endings and the saved mark are set as before.
- **R2** If the texts differed at the first comparison, the text is replaced as before this change,
  whatever the new comparison finds.

## Not in this change
- Keeping an edit that was made while the reload question was open. Reload discards the tab's text,
  as it does today when the texts differed at the first comparison.
- Telling the user, in the question or afterwards, about an edit made after the question was built.
- The answer Keep Mine.
- A reload that is applied without a question.
- P2-35 and P2-38.
