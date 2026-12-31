# "Could not look" is not "not there"

**Date:** 2026-12-31 · **Project:** NoteClarity (PR 40, APPS-91)

## Problem
Five findings about plugin install (P2-13 to P2-17). In two of them the code asked
`FileManager.fileExists` and took "no" for "absent". It also says no when a folder on the way
cannot be searched, or when a link leads nowhere. A deleted plugin could come back switched on,
and a plugin could lose its hold on its ID.

## Approach that worked
1. **Ask a question that can answer "I do not know".** `BundledPluginSeeder.isAbsent` calls `lstat`
   and is true only for `ENOENT`. Every other error counts as "something may be there".
2. **Read only the field you need.** The ID of a broken manifest was read with
   `JSONSerialization`, which fails as a whole on a number such as `1e999`. A `Decodable` with only
   `id` gets past it.
3. **Leave an approval with the code it was given to.** Moving it on a repeated install was a
   branch that could simply go. The check at loading already handles code that was not approved.
4. **Answer a wrong finding with a test.** Codex expected a linked plugin copy to lose an update.
   A test with two orders of events showed that a linked copy never gets one, and Codex agreed in
   the next round.

## What to watch for
- **Listing calls treat a link differently.** For a path that is itself a link,
  `subpathsOfDirectory` returned an empty list without an error, and `contentsOfDirectory` followed
  the link or threw. A digest built on the first call sees every linked folder as empty.
- **A fix for "absent" needs a third outcome.** After the first fix, a copy that could not be opened
  was compared anyway and called edited. It now goes to the existing "could not check" path.
- **Say less about the old behaviour.** Rounds 2 and 3 were mostly about sentences that promised
  too much or described `main` too broadly. The sentences were narrowed or cut.
- **The scratch profile can stand in for clicks.** With `NOTECLARITY_SUPPORT_DIR` set and
  `NOTECLARITY_FRESH_SUPPORT` unset, preferences are in `preferences.plist` in that folder. A stale approval and a failure note were written there to try the
  README's steps in the running app.

## What is still open
P2-29 (APPS-108) in `docs/reviews/2026-12-22-adversarial-review.md`, and no automated test
reaches the check at loading after a repeated install.
