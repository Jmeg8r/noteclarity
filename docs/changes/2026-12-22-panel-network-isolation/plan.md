---
change: 2026-12-22-panel-network-isolation
status: accepted
track: T2
intent: ./intent.md
spec: ./spec.md
accepted_by: claude
linear: pending
---
# Plan: close the two P1 panel leaks

## Files that change
- `NoteClarity/PluginSystem/PanelLinkGate.swift` (new)
- `NoteClarity/PluginSystem/PanelController.swift`, `PluginInstance.swift`
- `NoteClarityTests/PanelIsolationTests.swift` (new)
- `README.md` (panel paragraph)

## Order of work
1. James accepts evals.md.
2. Red commit, subject starting `test(panels): red`: the tests plus a gate that opens links
   directly, which is today's behaviour.
3. Fix commit: Lockdown Mode, the real gate, README. Set `build:` and `touches:`.
4. Full suite, PR, Codex review, merge.

## Risks
- The prompt interrupts people who click links in the Markdown preview. That is the cost of R2:
  WebKit reports scripted and real clicks alike.

## Agent pattern
none

## Proof
evals.md. Prototype result, uncommitted: 5 of 8 new tests fail before the fix, all 82 tests
pass after it.

## Options not taken
- Deleting the APIs with a user script: leaves WebTransport open in workers.
- WebKit's private peer-connection preference: private API, and leaves WebTransport open.
- Opening links only after a real mouse or key event: would break VoiceOver activation.
- A manifest list of allowed hosts: an API change, and a plugin could still send text there.

## Deviations
- The prompt's default button took a second red/fix pair. AppKit gives a button titled
  "Cancel" only the Escape key, so the first version had no default. Return is now bound to
  Cancel. The cost: Escape no longer dismisses this prompt.
- `link-prompt.png` is the real alert's layers rendered off screen, so the default button's
  tint is not visible in it. The test `testReturnKeyInThePromptMeansCancel` covers the binding.
- Codex round 1 found three gaps in the gate: requests queued before the first prompt each got
  their own, a request outlived its panel, and the host was shown without a length limit. The
  gate now reserves its slot at once, checks the panel before asking and before opening, and
  refuses hosts over 253 characters.
