---
change: 2026-12-22-panel-network-isolation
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
risk_reason: "If this breaks, a plugin with no network permission can send the user's document text out of the app."
touches:
  - NoteClarity/PluginSystem/PanelLinkGate.swift
  - NoteClarity/PluginSystem/PanelController.swift
  - NoteClarity/PluginSystem/PluginInstance.swift
  - NoteClarityTests/PanelIsolationTests.swift
  - README.md
---
# Intent: close the two P1 panel leaks

## Problem
James, 2026-12-22: "Fix the P1s", from docs/reviews/2026-12-22-adversarial-review.md (PR 26).
- P1-01: a panel without `network` can send data out over WebRTC.
- P1-02: panel script can open any https URL in the default browser with no user action.

Prototyping found a third channel of the same kind: WebTransport, also from a web worker.

## Proposed outcome
A plugin holding only `ui.panel` and `editor.read` cannot use WebRTC or WebTransport, and
cannot open a browser page unless the user says yes to that address.

## Affected users and systems
Everyone running panel plugins, including the bundled Markdown Preview and Document Statistics.

## Constraints
- Public WebKit API only; deployment target stays macOS 14.
- Entitlements unchanged. Bundled panels must keep rendering.

## Out of scope
The review's P2 and P3 findings. Panels that hold `network` keep WebRTC and WebTransport,
unless the Mac's own Lockdown Mode is on.

## Success signals
The rows in evals.md.

## Open questions
None.
