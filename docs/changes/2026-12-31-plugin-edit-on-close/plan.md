---
change: 2026-12-31-plugin-edit-on-close
status: accepted
track: T1
intent: ./intent.md
linear: APPS-109
---
# Plan: a tab that a plugin edits while it is saved is not closed

## Files that change
- `NoteClarity/App/AppState.swift`: one new private function saves a document for closing. It calls
  the existing `save`, and returns false with a message if the document is unsaved again afterwards.
  A file that cannot be found has its own message.
  `requestClose` and `handleTermination` call it instead of `save`. Close Others goes through
  `requestClose`.
- `NoteClarityTests/PluginEditOnCloseTests.swift`: new, seven tests with a real plugin.
- `README.md`: the Events section says what happens to an edit made in `document.saved`.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-30.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (three fail on behaviour, three controls pass)
2. The fix. → verify: the class, then the full suite
3. The documents. → verify: the text check in evals.md
4. Pull request, forge gate, Codex.

## Risks
- With a plugin that edits on save, the first close or quit stops, and the user has to close or quit
  again. For a quit this is new also when the draft would have kept the text.
- A plugin that edits on every save, even when nothing is left to change, keeps its tab open each
  time the answer is Save. Don't Save still closes it.
- If closing the last window started the quit, the quit stops and the message is not seen.
- A quit that stops leaves the tabs after that one unasked, as Cancel does.

## Agent pattern
none

## Proof
- P1: the tests that describe the finding fail on the code before the change, on behaviour.
- P2: all new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Save again by itself.** The second save would send the event again, and a plugin that edits each
  time would never finish. Leaving the event out would hide a save from other plugins.
- **Ask the question again.** It would be the same question twice in a row with no reason given.
- **Leave quitting as it is.** The draft does not help while backups are paused, and the user is not
  told that the file lacks the edit.

## Deviations
From Codex round 1 on PR 45:
- **The message could name the wrong cause.** A tab is also unsaved again if its file cannot be found just
  after the save. That case has its own message now, and the other one no longer names a plugin.
  Tested by `testClosingKeepsATabWhoseFileWentAwayAfterTheSave`, which fails on `d3cf820`. It is not in
  `check-red.sh`, because the accepted evals name three failing tests.
- **The message needs a window.** The promise is narrowed as James did for two earlier messages.
- The tests use their own plugin folder. A delayed session save they cause is not cancelled.
- Three older defects from that round are P2-35 to P2-37 in the findings list.

From Codex round 2 on PR 45:
- **The messages still said too much.** They now say only what the app knows: the file cannot be found,
  or the document has unsaved changes again.
- The tests set the app's own tabs aside, and put back those tabs, the panels, the Find state and the
  four preferences that loading a plugin and opening a file write.
- One more older defect is P2-38 in the findings list.
