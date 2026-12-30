# Fixing an adversarial review's findings without the review never ending

**Date:** 2026-12-23 · **Project:** NoteClarity (PRs 26 to 31)

## Problem
The 2026-12-22 adversarial review (`docs/reviews/2026-12-22-adversarial-review.md`) found two
P1 panel leaks and a list of P2s in saving and plugin install. The P1 fix passed review
quickly. The P2 fixes did not: every Codex round found new P2s, most of them in the code the
previous round's fix had added.

## Approach that worked
1. **Probe first, on the code that ships.** Each finding has a probe under
   `docs/reviews/2026-12-22-probes/` that shows the leak or the lost bytes, and a control
   that shows the probe can tell the difference. `webview.swift` is the example: the failed
   `fetch` alone proves nothing, because `example.invalid` never resolves; the STUN packets
   on a loopback listener are the evidence.
2. **Pick the platform switch over deleting APIs by script.** The panel leaks (WebRTC,
   WebTransport) were closed with WebKit Lockdown Mode for a plugin without the `network`
   permission, after `probes/channels.swift` showed script deletion still leaked. See the
   table in `docs/changes/2026-12-22-panel-network-isolation/spec.md`.
3. **Ask "is this the same file" by device and inode, not by path.** `FileIdentity`
   (`FileSaver.swift`) is compared wherever the code asks whether a file is the one a
   document read, or is open in another tab. Paths miss hard links, symlinks and a file
   moved while open. This is now a standard in `CLAUDE.md` section 3.
4. **When rounds keep finding new P2s, narrow the promise instead of adding code.**
   `2026-12-23-p2-data-integrity/plan.md` records rounds 1 to 7, each a FAIL. What ended it
   was James narrowing the scope in the spec's "What is promised, and what is not" section:
   the change promises the file itself is checked at the write, and says plainly that
   folders swapped by another program are not covered.
5. **Split a PR when two areas fail for different reasons.** After round 5 the plugin
   install work moved to its own change and PR (PR 29), as decided after round 4.
6. **Do not fix modal re-entrancy by queueing events.** PR 30 tried a guard that made file
   opens and rechecks wait while one of the app's own questions was open. It caused new
   findings and was reverted (`d333a28`). The cases it was for are recorded as open
   (P2-18 to P2-20) instead. Prefer a check at the point of use, or a narrower promise.
7. **Record a waiver where the next reader will look.** PRs 28, 29 and 30 merged without a
   Codex PASS on James's typed decision. Each plan.md quotes the decision and lists what
   stays open, and the findings list was updated in its own PR (PR 31), which did pass.

## Gotchas worth remembering
- `FileManager.replaceItemAt` changes a file's mode (640 became 600), so `FileSaver` does
  its own copy and rename.
- An atomic write through a symlink path replaces the link with a regular file, leaves a
  hard link's other name with the old contents, and drops extended attributes
  (`probes/atomic.swift`).
- The main checkout on James's Mac can be far behind forge `main`. Run `git fetch origin`
  and compare before reading code for a review; work in a worktree cut from `origin/main`.
- `check-red.sh` picks the newest commit whose message starts `test(p2): red`. Do not reuse
  that prefix for a later commit.
- A Codex run that ends with an empty output file has no verdict and is not a round.
