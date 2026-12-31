---
change: 2026-12-31-plugin-edit-on-close
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-109
source: conversation
build: done
risk: medium
risk_reason: "Decides whether a tab closes or the app quits after a save, and with it whether text in the tab is lost."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/PluginEditOnCloseTests.swift
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-31-plugin-edit-on-close/
---
# Intent: a tab that a plugin edits while it is saved is not closed

Source: finding P2-30 in `docs/reviews/2026-12-22-adversarial-review.md` (James, 2026-12-31:
"APPS-109").

## Problem
A plugin can edit the text in its `document.saved` event, as a formatter would. The event is sent
before the save returns. If the save came from the question asked when a tab with unsaved text is
closed, the app then closes the tab without looking again. The plugin's edit is not in the file and
is gone with the tab. Nothing is said.

Reproduced with tests on `main` at `a1dd70d`, for closing a tab and for Close Others.

Quitting goes on in the same way. There the last session backup should keep the text as a draft, if
backups are not paused or failing (read in the code, not tested). The file still lacks the edit and
nothing is said.

## Proposed outcome
- **R1** If a tab has unsaved text again when a save from a close question returns, the tab stays
  open and a message says why, while a main window is open. When closing the last window started the
  quit, there is no window to show it in. (James ruled the same way for two other messages on
  2026-12-30: `2026-12-29-text-fidelity-p2-06-07`, C10, and `2026-12-30-saving-p2-10-12`, R1.)
- **R2** The same check stops a quit.

## Not in this change
- An edit a plugin makes after its event has returned, for example when an answer from the network
  arrives.
- Writing the plugin's edit to the file as part of the same save.
- An ordinary save. The tab stays open there and already shows the edit as unsaved.
