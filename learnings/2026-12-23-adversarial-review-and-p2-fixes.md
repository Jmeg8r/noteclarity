# Fixing an adversarial review's findings without the review never ending

**Date:** 2026-12-23 · **Project:** NoteClarity (PRs 26 to 31)

## Problem
The 2026-12-22 adversarial review (`docs/reviews/2026-12-22-adversarial-review.md`) found two
P1 panel leaks and five P2s in saving, find scope and plugin install. The P2 fixes did not
pass review: every Codex round found new P2s, many of them in code an earlier round's fix
had added.

## Approach that worked
1. **Probe what can be probed, with a control.** The review's probes are in
   `docs/reviews/2026-12-22-probes/`. `webview.swift` shows why the control matters: the failed `fetch` alone proves nothing,
   because `example.invalid` never resolves; the STUN packets on a loopback listener are
   the evidence.
2. **Pick the platform switch over deleting APIs by script.** The network channels (WebRTC,
   and WebTransport, which turned up during the fix) were closed with WebKit Lockdown Mode
   for a plugin without the `network` permission. The table in
   `docs/changes/2026-12-22-panel-network-isolation/spec.md`, from that folder's
   `probes/channels.swift`, shows deleting the APIs by script still leaked WebTransport
   from a worker. Script-driven link opening,
   the other P1, is fixed separately in `PanelLinkGate.swift`.
3. **Do not ask "is this the same file" with path strings alone.** File matching uses
   resolved paths and device and inode (`FileIdentity`, `FileSaver.swift`), and the identity
   a document recorded where it has one. Path strings alone miss hard links, symlinks and a
   file moved while open. This is now a standard in `CLAUDE.md` section 3.
4. **When rounds keep finding new P2s, narrow the promise.**
   `2026-12-23-p2-data-integrity/plan.md` records rounds 1 to 7, each a FAIL. After round 7
   James narrowed the scope in the spec's "What is promised, and what is not" section.
   Round 8 still had open P2s, and James merged without a Codex PASS; the findings list
   records what stayed open.
5. **Split a PR when two areas fail for different reasons.** After round 5 the plugin
   install work moved to its own change and PR (PR 29), as decided after round 4.
6. **Do not fix modal re-entrancy by queueing events.** PR 30 tried a guard that made file
   opens and rechecks wait while one of the app's own questions was open, for the cases now
   listed as P2-18 and P2-19. It caused new findings and was reverted (`d333a28`); both
   stay open. P2-20, the timed session backup, was found outside the diff in round 5 and is
   open too.
7. **Record a waiver where the next reader will look.** PRs 28, 29 and 30 merged without a
   Codex PASS on James's decision. PR 30's `plan.md` quotes its waiver. The findings list
   records the decisions and the open findings for all three (PR 26 and PR 31).

## Gotchas worth remembering
- `FileManager.replaceItemAt` changes a file's mode (640 became 600), so `FileSaver` does
  its own copy and rename.
- `probes/atomic.swift` runs three separate experiments on an atomic write: through a
  symlink path it replaces the link with a regular file; on a hard-linked file it leaves
  the other name with the old contents; on a file with an extended attribute it drops the
  attribute.
- The main checkout on James's Mac can be far behind forge `main`. Run `git fetch origin`
  and compare before reading code for a review; work in a worktree cut from `origin/main`.
- Each change's `check-red.sh` selects the newest commit with a line that matches its own
  prefix (`test(p2): red` in `2026-12-23-p2-data-integrity`). Do not reuse a prefix in a
  later commit, in the subject or the body.
- A Codex run that ends with an empty output file has no verdict and is not a round.
