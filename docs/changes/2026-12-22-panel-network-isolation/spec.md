---
change: 2026-12-22-panel-network-isolation
status: accepted
track: T2
intent: ./intent.md
accepted_by: claude
linear: pending
skills_in_force: []
claude_config_sha: 514f011
chatprd_review_status: not-run:repo not in chatprd-repos.json
chatprd_review_attempts: 0
---
# Spec: close the two P1 panel leaks

## Flagged concerns
1. **DNS prefetch is unmeasured.** `<link rel="dns-prefetch">` could carry data in a host
   name. My log-based check could not see even its control lookups, so the result is UNKNOWN.
   Resolution: not claimed as closed; follow-up.
2. **Lockdown Mode turns off more than two APIs** (WebGL, for example). A third-party panel
   that needs those must hold `network`. Resolution: accepted and documented in the README.
3. **Only this Mac's WebKit was tested** (macOS 27.3). macOS 14 to 26 are untested.

## Requirements
- R1. In a panel without `network`, WebRTC and WebTransport are absent from the page, its
  frames and its workers.
- R2. No panel link opens in the browser without the user choosing Open for that address.
- R3. The prompt names the plugin and its ID, shows the real host, bounds the URL length, and
  defaults to Cancel.
- R4. Script cannot stack prompts, and the user can block a plugin's links until it is reloaded.
- R5. Bundled panels still render.

## Design
- `PanelController`: without `network`, set
  `defaultWebpagePreferences.isLockdownModeEnabled = true` before the web view is created.
  The existing content rule list stays.
- New `PanelLinkGate` (one per loaded plugin, so re-registering a panel does not reset it)
  with injected `ask` and `open` closures. The navigation delegate cancels first, then asks.

Evidence for Lockdown Mode, from `probes/channels.swift` on loopback ("leak" = packets arrived):

| Channel | Today | Delete APIs by script | Lockdown Mode |
|---|---|---|---|
| WebRTC, page and iframe | leak | closed | closed |
| WebTransport, page | leak | closed | closed |
| WebTransport, worker | leak | **leak** | closed |

## Security and data
The prompt says the address can contain document text. Nothing is logged.

## Acceptance checks
evals.md, E1 to E6.

## Open questions
None.
