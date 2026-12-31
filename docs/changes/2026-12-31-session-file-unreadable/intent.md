---
change: 2026-12-31-session-file-unreadable
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-110
source: conversation
build: done
risk: medium
risk_reason: "Decides whether the saved session on disk is replaced, and with it the list of open tabs and the link to unsaved drafts."
touches:
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/SessionFileTests.swift
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-31-session-file-unreadable/
---
# Intent: a session that cannot be looked at is not replaced

Source: finding P2-31 in `docs/reviews/2026-12-22-adversarial-review.md` (James, 2026-12-31:
"Fix session loss").

## Problem
The README says that session backups pause when the session file cannot be read. At launch the app
first asks whether the file exists, and takes "could not look" as "no". It then starts without
tabs and says nothing, and a later backup can replace the earlier session if access has returned.

Reproduced with tests on `main` at `5a072b5`:
- the app's folder cannot be searched at launch, and can be later;
- the app's folder is a link to a place that is away at launch and back later;
- `session.json` is itself a link that leads nowhere at launch.

The same question is asked about the last good draft. If the Drafts folder cannot be searched, the
session on disk stops naming that draft, so the next launch does not restore it. The draft file
itself stays.

## Proposed outcome
- **R1** At launch the app counts as having no earlier session only if its folder can be reached and
  nothing in it is named `session.json`. In every other case where the file cannot be read, backups
  pause for that run and a message says so, as they already do for an unreadable file.
- **R2** When a new draft cannot be written, the session keeps naming the last good draft unless that
  draft is known to be gone.

## Not in this change
- Resuming backups in the same run once the file can be read again, or loading that session then. As
  for an unreadable file today, that takes a restart.
- A session that becomes unreachable after the launch.
- Preferences and plugin files.
