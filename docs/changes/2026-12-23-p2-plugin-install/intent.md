---
change: 2026-12-23-p2-plugin-install
status: accepted
track: T2
author: james
accepted_by: claude
linear: pending
source: conversation
build: pending
chatprd_review_status: not-run:repo not in chatprd-repos.json
chatprd_review_attempts: 0
risk: high
risk_reason: "It decides which plugin code is installed, enabled and granted permissions. If it breaks, a plugin can run with a permission the user never approved, or a user's edited plugin can be overwritten."
touches:
  - NoteClarity/PluginSystem/BundledPluginSeeder.swift
  - NoteClarity/PluginSystem/PluginManager.swift
  - NoteClarity/PluginSystem/PluginInstance.swift
  - NoteClarityTests/PluginInstallTests.swift
  - CLAUDE.md
  - README.md
---
# Intent: fix the two plugin P2 findings

## Problem
James, 2026-12-23: "Fix P2s first", before PR 26 (the findings list) is merged and mirrored to
the public GitHub repo. Two of the five P2s are about plugins:

1. **P2-04** Plugins whose IDs differ only by letter case share one storage file.
2. **P2-05** A deleted bundled plugin comes back enabled, and fixes to bundled plugins never
   reach an existing install.

They were first fixed in PR 28 together with the three editor findings. Codex round 5 on that PR
still found three P2s in the plugin code, so, as decided after round 4, the plugin work moved
here. PR 28 keeps the editor findings.

## Outcome
One plugin cannot reach another's data by its choice of ID. Bundled plugins stay deleted, and
untouched copies get updates without gaining permissions or being switched on.

## Out of scope
The editor findings (P2-01 to P2-03, PR 28) and the P3 findings.
