---
change: 2027-01-01-apps-116-edit-during-encoding-question
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-116
source: linear
build: done
risk: medium
risk_reason: "Decides whether a save writes the file and marks the tab as saved; when wrong, text that is only in the tab is lost when the tab closes."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/EditDuringEncodingQuestionTests.swift
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2027-01-01-apps-116-edit-during-encoding-question/
---
# Intent: a save stops if the text changed while the encoding question was open

Source: finding P2-36 in `docs/reviews/2026-12-22-adversarial-review.md`, Linear APPS-116 (James,
2027-01-01: "APPS-116").

## Problem
When a text has characters that its encoding cannot hold, a save asks what to do: convert to UTF-8,
save with those characters replaced, or cancel. `write` in `AppState.swift` takes the text before it
asks. The question is a modal window, and plugin work that was already on its way still runs while
it is open. If the text is different when the answer is "Convert to UTF-8" or "Save Lossy", the
file gets the earlier text and the tab is then marked as saved. The change is only in the tab. If
the tab is closed, no question is asked and the change is gone.

Read in the code at `0c8fc7b`. Not reproduced: the question has no test seam, so no test can answer
it yet.

## Proposed outcome
- **R1** If the tab's text is not the same, byte for byte, after the answer "Convert to UTF-8" or
  "Save Lossy" as it was when the save took it, the save stops. Nothing is written, the encoding is
  not changed, and the save does not mark the tab as saved: unsaved edits stay unsaved. A message
  says that the text changed while the question was open, while a main window is open. An edit that
  was undone before the answer leaves the same text, and the save goes on. Cancel stops the save as
  before, with no message.
- **R2** A save that stops this way counts as not saved for a close or quit question: the tab stays
  open, or the quit stops. This is what a failed save already does.

## Not in this change
- Writing the new text under the answer given for the old one. The user answered for the text they
  could see.
- A change to the encoding or the line ending while the question is open.
- A reload accepted while the question is open. The reload can mark the tab as saved. The answer to
  the encoding question stops the save only if the text then differs from the text taken before the
  question.
- A change while the mixed line endings question is open. The text is taken after that question.
- A change while a Save As panel or a close question is open (P2-18 to P2-20, APPS-93).
- P2-35, P2-37 and P2-38.
