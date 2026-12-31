# An honest check exposes what the wrong one hid

**Date:** 2026-12-31 · **Project:** NoteClarity (PR 43, APPS-110)

## Problem
At launch the app asked `fileExists` about `session.json` and took "could not look" as "there is
none" (P2-31). A later backup could then replace the earlier session. The same question was asked
about the last good draft, so the first version of the fix changed both places. Codex failed it
three times.

## Approach that worked
1. **Make the check honest where the harm is.** At launch, only a confirmed "nothing has this name"
   counts as no earlier session. Otherwise the app tries to read the file. If that fails, the
   existing path pauses backups and says so.
2. **Look for the file in the folder you opened.** Two lookups by path leave a gap in which the path
   can stop leading to the folder. `AppState.isAbsent` opens the folder and looks for the name inside
   it with `fstatat`.
3. **Notice when findings share a cause.** One finding in each of the three failed rounds was about
   `draftEntries`, which remembers the last draft of each document. The first two were fixed one at a
   time, and one more case was left. Then the work stopped, and James chose to split
   the draft part off.
4. **Prove the split with a comparison.** An eval row checks that `saveSession` is identical, line for
   line, to the version before the change. It was run on both versions before it was accepted: it
   passed on the old code and failed on the branch.

## Why the second place was different
In `saveSession` the wrong "no" was hiding another defect. `draftEntries` also kept drafts that were
already deleted, but while the folder could not be searched, `fileExists` said "no" and they were not
used. With an honest check, the app could name a deleted draft again, with the file it was a draft
of. The launch check had no such remembered state behind it.

The opposite mistake is as bad. The fixes made the app forget a draft before it was deleted. If saving
the session and deleting the draft both failed, it could forget a draft that still existed. No test
covers that case.

## What was left out on purpose
- **Resuming backups in the same run.** The earlier tabs would have to be merged with those opened
  since. That is a feature.
- **A third fix for drafts.** A rule is proposed in APPS-114, not built.

## The rule
Before replacing a check that gives a wrong "no", list what the code does with each answer, and which
remembered state only the wrong "no" kept out of use. If there is such state, fix how long it is
remembered first, or leave that place for its own change.

## What is still open
P2-33 (APPS-113) and P2-34 (APPS-114) in `docs/reviews/2026-12-22-adversarial-review.md`. The first
two attempts at P2-34 are in the history of `main`, up to `6be1026`, and were taken out again before
the merge. Merging those commits again brings nothing back; the work has to be applied anew.
