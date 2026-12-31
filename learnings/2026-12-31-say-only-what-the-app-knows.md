# A message may say only what the app knows

**Date:** 2026-12-31 · **Project:** NoteClarity (PR 45, APPS-109)

## Problem
A plugin can edit the text in its `document.saved` handler. If the save came from the question asked
when closing a tab, the app closed the tab straight afterwards and the edit was gone (P2-30).

## Approach that worked
1. **Look again after the step that can run other code.** `save` sends plugin events before it
   returns, so its "true" does not mean that the document is still saved. `saveBeforeClosing` checks
   `isDirty` after it. Closing and quitting both call it, so the check exists once.
2. **Reproduce with a real plugin and no clicks.** The tests write a plugin into their own folder,
   call `scan()`, store approval for its validated identity through `grantStore`, then call
   `setEnabled`. They replace `askSaveBeforeClosing` with a closure that gives the answer. A Swift
   block set in the plugin's `context` counts the events and can act at that moment.
3. **Set the app's own tabs aside in the tests.** `app.documents` is replaced during a test and put
   back afterwards, so Close Others and quit see only the test's tabs.

## What took the review rounds
The check itself was right from the first version. Codex failed it twice, and the P2s about the app
were about what the user is told:
- "Changed again by a plugin" was wrong when the new file could not be found.
- "Its file is no longer there" and "was changed again" were still too much. A failed look at the
  file marks a tab as unsaved too, and a file can still exist in a folder the app cannot search.
- The final messages say that the file cannot be found now, or that the document counts as unsaved
  again. Both follow from the state that the code tests.

## What was left out on purpose
- **Saving again by itself.** The event would be sent again, and a plugin that edits on every save
  would never finish.
- **A message without a main window.** James accepted that limit for two earlier messages.

## The rule
Write a message from the condition in the `if`, not from the case you had in mind. If the condition can
be true for another reason, name the state and leave the cause out.

## What is still open
P2-35 to P2-38 (APPS-115 to APPS-118) in `docs/reviews/2026-12-22-adversarial-review.md`: other ways
in which text changed at the wrong moment can be dropped. None is reproduced yet.
