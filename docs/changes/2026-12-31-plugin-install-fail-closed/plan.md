---
change: 2026-12-31-plugin-install-fail-closed
status: accepted
track: T1
intent: ./intent.md
linear: APPS-91
---
# Plan: what cannot be checked is not taken as absent

## Files that change
- `NoteClarity/PluginSystem/BundledPluginSeeder.swift`: new `isAbsent`, true only when `lstat`
  answers `ENOENT`. It replaces `fileExists` in the three places that ask whether a bundled plugin
  has a copy (R1).
- `NoteClarity/PluginSystem/PluginManager.swift`
  - `scan` skips a folder only if it could be reached and `isAbsent` says it has no manifest (R2).
  - `readID` decodes the ID alone, with the decoder that reads whole manifests (R3).
  - `applySeedChanges` no longer moves an approval on a repeated install (R4).
- `NoteClarityTests/PluginInstallTests.swift`: eleven tests.
- `README.md`: the paragraph about getting the originals back (R5).
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-13 to P2-17.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (six fail on behaviour, five controls pass)
2. The fix. → verify: the class, then the full suite
3. The documents. → verify: the text check in evals.md
4. Pull request, forge gate, Codex.

## Risks
- If the Plugins folder cannot be searched on the very first run, every bundled plugin is noted as
  having had a copy, so none is installed once the folder is repaired. The README's steps bring
  them back. The other choice could bring back a plugin the user deleted.
- A bundled plugin that is installed again after the app got a newer version of it asks for
  approval again, where `main` approved it without asking. So does one whose approved copy had
  been edited in `plugin.json` or its main file.
- A linked plugin whose target is away is named in the message about unreadable plugins at each
  launch or reload, until the target is back or the link is removed.

## Agent pattern
none

## Proof
- P1: the tests that describe the findings fail on the code before the change, on behaviour.
- P2: all 49 tests of the class pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Keep moving the approval when the old one was for an earlier version of the app's code.** The
  app does not keep the approval identities of earlier versions, so this needs new stored data.
- **Clear the failure note when the record file is missing**, so that the README's steps work at
  the first try. A missing record is also what a failed run leaves, which the note exists for.

## Deviations
None yet.
