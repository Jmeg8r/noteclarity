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
  has a copy (R1). A copy that is there but cannot be opened is reported as not checked, and is
  not compared.
- `NoteClarity/PluginSystem/PluginManager.swift`
  - `scan` skips a folder only if it could be reached and `isAbsent` says it has no manifest (R2).
  - `readID` decodes the ID alone, with the decoder that reads whole manifests (R3).
  - `applySeedChanges` no longer moves an approval on a repeated install (R4), and `scan` no longer
    shows an approval for other permissions as this plugin's.
- `NoteClarityTests/PluginInstallTests.swift`: eleven tests, and five for cases from the reviews.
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
- A bundled plugin that is installed again is switched off, and asks for approval when it is
  enabled, if its `plugin.json` or main script is not the approved one. That happens when the
  approved copy was edited in one of them, or when the app got a version that changes one of
  them. `main` approved it without asking if it wanted no more permissions than before. When
  the check at loading rejects the approval, it saves the choice as "off", even if the approved
  copy is put back. A duplicate ID prevents that check and leaves the saved choice as it was.
- While the check of one bundled plugin keeps failing, a failure note stays, and originals named
  in it do not come back. The README says to resolve the error first.
- A copy that is a link counts as edited whatever it holds, as before, because the comparison does
  not follow a link. It is never replaced by an update.
- A link leading nowhere, or a plain file, under a bundled plugin's name is reported at each launch
  as not checked. `main` could mistake the link for an absent copy and the file for an edited one.
- A linked plugin that was seen before and whose target is away is named in the message about unreadable plugins at each
  launch or reload, until the target is back or the link is removed.

## Agent pattern
none

## Proof
- P1: the tests that describe the findings fail on the code before the change, on behaviour.
- P2: all tests of the class pass, at least 49.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Keep moving the approval when the old one was for an earlier version of the app's code.** The
  app does not keep the approval identities of earlier versions, so this needs new stored data.
- **Clear the failure note when the record file is missing**, so that the README's steps work at
  the first try. A missing record is also what a failed run leaves, which the note exists for.

## Deviations
- Codex round 1 found that a linked copy that cannot be opened was called edited, that Settings
  could show the permissions of an approval for other code, and that a manifest without a usable
  ID gave up the folder's ID. All three are fixed here. R4 and the README were more general than
  the code, which switches the plugin off; the words were corrected, not the code.
- Codex round 2 found the words still too general in three places: R4 without a saved choice, the
  README's second try while another error stands, and when a newer version asks for approval.
  They were narrowed. It also expected a linked copy to lose an update after having been closed;
  a test shows that a linked copy never gets one.
- Codex round 3 agreed with that, and found two sentences in the risks above that said too much
  about a duplicate ID and about `main`. They were corrected.
