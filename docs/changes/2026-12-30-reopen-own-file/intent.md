---
change: 2026-12-30-reopen-own-file
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-104
source: conversation
build: done
risk: medium
risk_reason: "A reopened tab can become a different file, so the next edit and save go to a file the user did not choose."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarity/App/FileSaver.swift
  - NoteClarity/UI/MainWindowView.swift
  - NoteClarityTests/SessionReopenTests.swift
  - NoteClarityTests/StartupMessageTests.swift
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-30-reopen-own-file/
---
# Intent: a tab reopens with the file it had

Source: finding P2-11 in `docs/reviews/2026-12-22-adversarial-review.md` (James, 2026-12-30:
"Start APPS-104"). It was split out of PR 36 after three review rounds.

## Problem
A tab without unsaved edits is reopened by its name. If the name is a link that was redirected
while the app was closed, or has itself become a link, the tab shows the other file, and the
next edit is saved into it.

Reproduced on `main` at `c655974` with tests: a redirected link, a redirected link whose old
target is gone, a path that became a link, a hard link to another file at the tab's path, and one
tab taking the file of another. Two related cases: a tab is not reopened when only its link
is gone, and another tab becomes active when earlier ones are not reopened.

## Proposed outcome
For a tab without unsaved edits, when the session recorded its file and that file's version, and
no tab with unsaved edits is restored for the same file (that one is kept instead, as before):
- **R1** The tab reopens with its own file if, by device and inode, the opened name or the recorded
  path leads to it. At the recorded path the inode alone is enough if the resolved path is byte for
  byte the recorded one. If the name does not lead to the file, the tab takes the file's own name
  and a message says so.
- **R2** If its own file is at neither place, a file saved anew at the recorded path is reopened
  when the opened name still leads to exactly that path, compared byte for byte after all links are
  followed. A file there that has other hard links, or that
  another tab in the session found as its own (R1), is a different file and is not taken.
- **R3** Otherwise the tab is not reopened and a message says so. That includes an own file that is
  found but cannot be read: no other file is shown for it.
  Messages from startup stay until the main window has appeared, and are then all shown together
  for the usual few seconds. When there are many, some may not fit in the window and go unseen.
- **R4** The tab that was active is active again if it was reopened.
- **R5** A session that did not record the file or its version reopens tabs by name, as before.

## Not in this change
- Tabs with unsaved edits. They keep their text and their recorded file, as before. If the saved
  text cannot be read, the tab falls back to its file, as before, which is now found by R1 to R3.
- Two files that exchanged names while the app was closed. Neither tab finds its own file, so R2
  decides: each shows the file its name leads to, as before, unless that file has other hard links.
- A running app: what a tab, Copy Path and Reveal in Finder do when a link is redirected while
  the tab is open.
- Finding a file that was moved to a place neither the name nor the recorded path leads to.
- Which file is meant when another program changes the disk while the session is being restored.
  The file that is read is compared with the one that was found, and no more is promised.
- A queue for messages. More of them than fit in the window are not shown one after the other
  (James, 2026-12-30, on this choice: "Option 1", a narrower promise).
- P2-18 to P2-20 (APPS-93), P2-26 to P2-28.
