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
A failed or cancelled Save As leaves the document exactly as it was before the review, unless
the user chose Reload in that review; the review always asks first. Opening a moved file either
makes its tab follow it or does not show that tab as the opened file. A tab whose name another
tab's file was moved onto becomes an untitled copy of its text.

## Out of scope
P2-10 to P2-17, and everything the spec of `2026-12-23-p2-data-integrity` lists as not promised.
