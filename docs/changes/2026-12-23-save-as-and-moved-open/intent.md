---
change: 2026-12-23-save-as-and-moved-open
status: accepted
track: T1
author: james
accepted_by: claude
linear: pending
source: conversation
build: pending
risk: high
risk_reason: "It changes which file a tab saves to after a file is moved, and when the mixed-endings question is asked. If it breaks, a save can go to the wrong file or convert line endings without asking."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/FileFidelityTests.swift
  - docs/reviews/2026-12-22-adversarial-review.md
---
# Intent: fix P2-08 and P2-09

## Problem
James, 2026-12-23: "Fix both". Two of the ten P2s left open when PR 28 merged are gaps in the
last fixes made on that PR (`docs/reviews/2026-12-22-adversarial-review.md`):

1. **P2-08** A Save As that reviews the document's own moved file and then fails puts the file
   binding back but not the mixed-endings flag, so a later Save can convert without asking.
2. **P2-09** Opening a file that an open document's file was moved to can show that document
   without it following the file, so saving recreates the old name.

## Outcome
If Save As fails or is cancelled after reviewing the document's own file, it restores the
previous file binding, disk version and mixed-endings flag, unless the user chose Reload in
that review. The review asks before replacing the buffer, even when automatic reload is on.
Keeping the buffer in that review can leave a clean document marked unsaved.

Opening a moved file either makes its tab follow it or does not show that tab as the opened
file. When the file was moved onto a name another open tab holds, opening that name activates
no tab and says why; both tabs keep their names and text. While the moved file's tab is open
and still records that file, the tab at that name cannot save over it. After that tab closes,
or after the user answers a question that binds it to another file, the file at that name is
an ordinary outside change to the tab that holds the name.

Not covered, and recorded as open findings: a recheck or a file open that the app handles
while one of its own questions is on screen, and a session backup taken while a Save As
question is open (plan.md, Left open).

## Out of scope
P2-10 to P2-17, and everything the spec of `2026-12-23-p2-data-integrity` lists as not promised.
