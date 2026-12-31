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
the earlier tabs and says nothing, and a later backup can replace the earlier session if access has
returned.

Reproduced with tests on `main` at `5a072b5`:
- the app's folder cannot be searched at launch, and can be later;
- the app's folder is a link to a place that is away at launch and back later;
- `session.json` is itself a link that leads nowhere at launch.

## Proposed outcome
- **R1** At launch the app counts as having no earlier session only if its folder can be reached and
  nothing in it is named `session.json`. In every other case where the file cannot be read, backups
  pause for that run and a message says so, as they already do for an unreadable file.

## Not in this change
- Drafts. If the Drafts folder cannot be searched, the session stops naming the last good draft. That
  was R2 here until James split it out on 2026-12-31, after Codex round 3; it is P2-34 (APPS-114).
- Resuming backups in the same run once the file can be read again, or loading that session then. As
  for an unreadable file today, that takes a restart.
- A session that becomes unreachable after the launch.
- Preferences and plugin files.
