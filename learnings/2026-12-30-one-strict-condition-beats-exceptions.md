# One strict condition beats a rule with exceptions

**Date:** 2026-12-30 · **Project:** NoteClarity (PR 38, APPS-104)

## Problem
A tab without unsaved edits was reopened by its name. If the name was a link that had been redirected while the app was
closed, the tab showed another file, and the next edit was saved there (P2-11). The first attempt,
in PR 36, was split off after three failed reviews. PR 38 started again with a new rule and passed
in round 7.

## Approach that worked
1. **Find first, open later.** `ownFile(of:)` looks for every tab's own file before any tab is
   opened. A file that one tab recognises can then be refused to another, in either order.
2. **Give the tab the name of its file.** When the link leads elsewhere but the tab's own file is
   found and reopened, the tab takes that file's name. Copy Path, Reveal in Finder and plugins then need no change.
3. **Replace exceptions by one strict condition.** Round 1 led to an exception for other capitals.
   Round 2 found that it let in a file from a replaced folder, and round 3 found a narrower way to
   do the same. The answer: when device and inode do not both match, the resolved path must be the
   recorded path byte for byte. One cost is that a file saved anew with other capitals is skipped.
   The owner accepted that. The plan's risks list the others.
4. **Try a finding on the real thing where that is cheap.** A small case-sensitive disk image showed
   the round 3 problem on the old code and its absence on the new code.

## What to watch for
- **A red check compiles the test file against old code.** A test that used names new in this change
  was added to that file, and the red check stopped working. It went to a file of its own. Rerun
  the red check after every commit that changes the test file; it reads the file from `HEAD`.
- **Check which name a tab really has.** In the running app, opening a link with `open -a` left the
  real file's name in the session. The link's name was written into the scratch session to try that
  case.
- **Messages from startup need a window.** They used to count down while the session was still being
  restored. They now wait for the main window (`mainWindowAppeared`).
- **When the last finding asks for new machinery, ask.** Showing every one of very many messages
  would have needed a queue. The owner chose a narrower promise.

## What is still open
In saving: P2-18 to P2-20 (APPS-93) and P2-28 (APPS-105) in
`docs/reviews/2026-12-22-adversarial-review.md`.
