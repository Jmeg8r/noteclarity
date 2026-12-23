---
change: 2026-12-22-panel-network-isolation
status: accepted
accepted_by: james
risk: high
note: written before any code commit; rows map to spec R1-R5; E1 is pinned to the red commit by its subject
---
# Evals: panel-network-isolation

| ID | Req | Check | Kind | Command | Expected |
|----|-----|-------|------|---------|----------|
| E1 | R1-R4 | The new tests fail on today's behaviour (run in a throwaway worktree) | command | `git checkout --detach "$(git log --format=%H -1 --grep='^test(panels): red')" && bash Scripts/test.sh -only-testing:NoteClarityTests/PanelIsolationTests` | 65 |
| E2 | R1 | No WebRTC or WebTransport in page, frame or worker without `network`; the control with `network` still finds WebRTC | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/PanelIsolationTests/testPanelWithoutNetworkHasNoWebRTCOrWebTransportInPageFrameOrWorker -only-testing:NoteClarityTests/PanelIsolationTests/testPanelWithNetworkStillHasWebRTC` | 0 |
| E3 | R2, R4 | A scripted click opens nothing unless confirmed; Block stops later prompts; prompts do not stack | command | `bash Scripts/test.sh -only-testing:NoteClarityTests/PanelIsolationTests` | 0 |
| E4 | R5 | Full suite passes, including the bundled Markdown panel rendering | command | `bash Scripts/test.sh` | 0 |
| E5 | R3 | The real prompt shows plugin name, ID and host, with Cancel as the default button | james-check | - | screenshot in the PR |
| E6 | R1-R4 | Codex reviews the full PR at its head and returns PASS | james-check | - | verbatim comment on the PR |
