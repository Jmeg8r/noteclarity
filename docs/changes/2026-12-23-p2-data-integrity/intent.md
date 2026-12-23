---
change: 2026-12-23-p2-data-integrity
status: accepted
track: T2
author: james
accepted_by: claude
linear: pending
source: conversation
build: done
chatprd_review_status: not-run:repo not in chatprd-repos.json
chatprd_review_attempts: 0
risk: high
risk_reason: "It changes how every save reaches the disk. If it breaks, a user can lose file contents."
touches:
  - NoteClarity/App/FileSaver.swift
  - NoteClarity/App/AppState.swift
  - NoteClarity/Models/TextModel.swift
  - NoteClarity/Search/Search.swift
  - NoteClarity/Editor/EditorController.swift
  - NoteClarity/UI/StatusBarView.swift
  - NoteClarity/PluginSystem/PluginInstance.swift
  - NoteClarityTests/FileFidelityTests.swift
  - README.md
---
# Intent: fix the five P2 findings

## Problem
James, 2026-12-23: "Fix P2s first", before PR 26 (the findings list) is merged and mirrored to
the public GitHub repo.

1. **P2-01** Saving through a symlink replaces the link and leaves the real file unchanged.
   Hard links split and Finder tags are lost.
2. **P2-02** A file with mixed line endings is rewritten in one style on save, with no notice.
3. **P2-03** Replace with "in selection" on edits text outside the selection.
4. **P2-04** Plugins whose IDs differ only by letter case share one storage file.
5. **P2-05** A deleted bundled plugin comes back enabled, and fixes to bundled plugins never
   reach an existing install.

After Codex round 5, items 4 and 5 moved to the change `2026-12-23-p2-plugin-install`. This
change keeps items 1 to 3.

## Outcome
Saving and replacing change only what the user asked for.

## Out of scope
The ten P3 findings, and the plugin findings P2-04 and P2-05.
