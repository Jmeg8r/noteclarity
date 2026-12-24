---
change: 2026-12-23-save-as-and-moved-open
status: accepted
track: T1
intent: ./intent.md
linear: pending
---
# Plan: fix P2-08 and P2-09

## Files that change
- `NoteClarity/App/AppState.swift`: `saveAs`, `activate(_:openedAs:)`, and the "open in another
  tab" check in `handleExternalChange`.
- `NoteClarityTests/FileFidelityTests.swift`: three tests in the red commit, more after review.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark the two findings fixed.

## Order of work
1. James accepts evals.md.
2. Red commit, subject starting `test(save-as): red`: the three tests, failing.
3. Fix commit:
   - `saveAs` remembers the binding and the mixed-endings flag before it reviews the document's
     own file, and puts both back whenever the write then fails, also when the path is the same.
   - `activate(_:openedAs:)` shows the tab only if it followed the file. If the tab cannot
     follow (the file is over the open limit, or cannot be read), nothing is activated and a
     message says why. If another open tab holds that name, it does not try to follow: nothing
     is activated and a message says to close one of the two tabs (round 2). Before that the
     tab followed: at first the other tab was only marked unsaved and kept its name, and after
     round 1 it lost its name and became an untitled copy. This check comes before the
     hard-link shortcut (round 3).
   - Only one open tab may claim a file (round 3). The "open in another tab" check runs again
     after a reload question returns, before the text or the binding changes. A save does not
     take its unchanged-file shortcut when another tab is bound to the path or read the file
     now there. The old name counts as still there only when no link is on the way to it.
   - The "open in another tab" check is as on `main`: any other tab that holds the file, by
     device and inode, by path or by link, blocks binding to it (round 2; before that a tab
     that merely sat at the path did not block).
   - `openDocument` looks for the tab that read the file, then the tab at the exact path, then
     a tab linked to it.
4. Full suite, PR, Codex review, merge. Mark P2-08 and P2-09 fixed in the findings list.

   - An abandoned follow puts the earlier tab back only if the follow's own question still
     holds the screen (round 4).
   - Tried after round 4 and taken out after round 5: a guard that made file opens and
     rechecks wait while a save, close or review was running (`6d6396b`, reverted).

## Risks
- The ownership check is used by every outside-change review. The existing tests for hard
  links and redirected links to another tab's file must stay green.

## Decisions
- James, 2026-12-23: yes to the behaviour when file A is moved onto open file B's name and B is
  opened. A's tab follows its file and takes B's name; B's tab is told its file was replaced
  and keeps its text as unsaved; if A's tab cannot follow, no tab is activated and a message
  says why.
- Claude, 2026-12-23, after round 1: "keeps its text as unsaved and cannot save over it" is
  done by making B's tab an untitled copy, so it also loses B's name. Chosen over keeping the
  name with a block on saving, because a block has to hold in every save path and after A's
  tab closes. James has been told.

- James, 2026-12-23, after round 2: "Refuse and tell me". This replaces the two decisions above
  for the case where A's file is moved onto B's name. Opening B activates nothing and a message
  says to close one of the two tabs. B's tab keeps its name and text. It is blocked from saving
  over the file while A's tab is open; after A's tab closes, the file at B's name is an ordinary
  outside change, as the spec of `2026-12-23-p2-data-integrity` says. Chosen because three of
  round 2's five P2s were in the displacement code added after round 1.

- James, 2026-12-23, after round 4: "Add the guard". Chosen over waiving the Codex PASS and
  recording the round 4 findings as open. Five findings of rounds 2 to 4 came from the app
  handling a recheck or a file open while one of its own questions was on screen.

- James, 2026-12-23, after round 5: "Remove guard, waive". The guard is reverted; the one-line
  fix for the tab that is put back stays. James waives the Codex PASS for PR 30, as he did for
  PR 28 and PR 29. What stays open is listed under Left open and goes into the findings list
  in the docs PR.

## Left open
Not fixed by this change. Each needs the app to handle something while one of its own
questions is on screen.
- Codex round 4, P2-1: during a Save As's mixed-endings question a recheck can let a second tab
  adopt the file the saving tab read. After a cancel both tabs record it. The second tab's
  save is refused, but which tab is shown for the name depends on tab order. Also on `main`
  in its own form (the rollback of this change restores the record).
- Codex round 4, P2-2: a file opened while a Save As question is open gets its own tab, and
  the Save As then writes to it and binds to it too. Also on `main`.
- Codex round 5, outside the diff: the timed session backup can record a Save As's provisional
  binding while its question is open, and a cancel does not correct the backup. Also before
  this change in part.

## Proof
evals.md, accepted by James in `1e8143a`. Red commit `93097d9`: the three tests fail and the
control `testOpeningAFileThatWasMovedFollowsIt` passes (74 tests run in the fidelity class).
Fix commit `c0bbb8e`: full suite 201 tests, 0 failures; `bash Scripts/check-plugins.sh` exit 0;
`check-red.sh` exit 0.

## Results
Codex round 1 (full, `91d2e6e`, 102,543 tokens): FAIL, four P2 and one P3. Failing tests in
`efe0b34`, fix in the commit after it.
- P2, Save As review reloads a clean document without asking and keeps the moved binding: the
  review now always asks. `testSaveAsOntoItsOwnMovedFileAsksBeforeReloadingACleanDocument`.
- P2, a symbolic link left at the old name stops the follow: the shortcut now asks about the
  old name itself. `testOpeningAMovedFileFollowsItPastASymlinkLeftAtTheOldName`.
- P2, the displaced tab can save once the owner closes: it becomes an untitled copy.
  `testADisplacedTabBecomesAnUntitledCopy`.
- P2, displacing reviews the file and can reload the displaced tab's text: no review any more.
  `testADisplacedTabKeepsItsTextWhenTheFileChangesDuringTheQuestion`.
- P3, the failed-follow test could pass without the failure: it now asserts the message and
  the binding.
Full suite after the fix: 205 tests, 0 failures.

Codex round 2 (change review `91d2e6e..81e479c`, 104,691 tokens): FAIL, five P2 and two P3.
James chose to refuse instead of displacing. Failing tests in `6e8ccb1` (78 fidelity tests run,
the three below fail), fix in `6ed26cb`.
- P2, a recheck binds the moved tab to the held name through a symbolic link, so opening the
  name skips displacement: the check blocks that binding again.
  `testARecheckDoesNotBindATabToANameAnotherTabHolds`.
- P2, the tab to be displaced can reload during the owner's question: no follow is tried and
  no question is asked when another tab holds the name.
  `testOpeningANameAnotherTabsFileWasMovedOntoIsRefused`.
- P2, a failed draft backup restores the displaced tab's name: displacement is removed.
- P2, a tab whose old name links to the opened name is picked before the tab at that name:
  the exact path comes first. `testOpeningANameShowsItsOwnTabBeforeOneLinkedToIt`.
- P2, the intent promised more rollback than the code gives: the Outcome is reworded.
- P3, teardown misses untitled displaced tabs, and one test hid a failed write: both tests
  that made such tabs are removed with displacement.
`testADisplacedTabBecomesAnUntitledCopy` and
`testADisplacedTabKeepsItsTextWhenTheFileChangesDuringTheQuestion` are removed. The red
commit's `testOpeningANameAnotherTabsFileWasMovedOntoFollowsTheFile` is now
`testOpeningANameAnotherTabsFileWasMovedOntoIsRefused`; `check-red.sh` runs at the red commit,
where the old name still exists.
Full suite after the fix: 205 tests, 0 failures; `bash Scripts/check-plugins.sh` exit 0.

Codex round 3 (change review `81e479c..ecc2d9b`, 129,478 tokens): FAIL, three P2 and two P3,
and one P2 outside the diff. Three P2s are two tabs with a claim on one file; the fourth is an
old name that no longer resolves to itself. Failing tests
in `5961f54` (82 fidelity tests run, the four below fail), fix in `ce8aed8`.
- P2, a hard link at the old name bypasses the refusal: the refusal comes first.
  `testOpeningAHeldNameIsRefusedWhenTheOldNameIsAHardLink`.
- P2, another tab takes the name during the reload question: the check runs again after the
  question, and the tab that was showing is put back.
  `testAFollowIsAbandonedWhenAnotherTabTakesTheNameDuringTheQuestion`.
- P2, a cancelled Save As leaves a second tab able to save over the moved file: a save no
  longer skips the review when another tab claims the file. The rollback stays.
  `testATabCannotSaveOverAFileAnotherTabReadAfterACancelledSaveAs`.
- P2 (outside the diff, also on `main`), a linked folder at the old name stops the follow:
  the old name must resolve to itself. `testOpeningAMovedFileFollowsItPastALinkedFolderAtTheOldName`.
- P3, the refusal test could accept another test's message: it counts only a message made by
  its own open, and fails if a question is asked.
- P3, this plan misstated what rounds 0 and 1 did to the other tab: corrected above. The
  comment on `activate(_:openedAs:)` now covers refusal and a failed follow.
Full suite after the fix: 209 tests, 0 failures; `bash Scripts/check-plugins.sh` exit 0.

Codex round 4 (change review `ecc2d9b..015862a`, 125,876 tokens): FAIL, three P2 and two P3.
James chose to add the guard. Failing tests in `e42e1c1` (84 fidelity tests run, the three
below fail), fix in `6d6396b`. After round 5 the guard was reverted: the first two findings
below are open again (Left open), their two tests are removed, and the round 3 test
`testATabCannotSaveOverAFileAnotherTabReadAfterACancelledSaveAs` is back. The third fix stays.
- P2, after a cancelled Save As two tabs record one file, and tab order decides whether the
  name is refused: the recheck that let the second tab adopt the file now waits until the
  save has ended and the first tab's record is back. The round 3 test for the state after it
  is replaced by `testARecheckDuringASaveQuestionWaitsUntilTheSaveEnds`. After the save ends,
  the waiting recheck asks the first tab about the new file at its own name, as any outside
  change would.
- P2, Save As writes to a file another tab opened during its question (also on `main`): the
  open waits. `testAnOpenDuringASaveAsQuestionWaitsUntilTheSaveEnds`.
- P2, an abandoned follow hides a tab shown since: the earlier tab is put back only if the
  follow's own question still holds the screen.
  `testAnAbandonedFollowDoesNotHideATabShownDuringTheQuestion`.
- P3, two tests could accept an older "could not follow" message: they count only a new one.
- P3, this plan said all four round 3 P2s were two tabs on one file: corrected above.
Full suite after the fix: 211 tests, 0 failures; `bash Scripts/check-plugins.sh` exit 0.

Codex round 5 (change review `015862a..98841d6`, 131,355 tokens): FAIL, three P2 and two P3,
and one P2 outside the diff. All three P2s were in the guard: a deletion notice that waited
lost its protective effect, a delayed open could show stale contents or make a second owner,
and the queue drained re-entrantly. James chose to remove the guard and waive. The guard
commit is reverted in full, so those three no longer apply. Both P3s were about the two guard
tests, which are removed. The P2 outside the diff is under Left open.
Full suite after the revert: 210 tests, 0 failures; `bash Scripts/check-plugins.sh` exit 0.

## Review budget
Codex rounds: 8. This is a new change on merged code, so the count starts at 1.

## Deviations
- "Files that change" lists `docs/reviews/2026-12-22-adversarial-review.md`, and step 4 says
  the two findings are marked fixed as part of this change. PR 30 did not touch that file.
  James asked for the findings list to be updated in a small docs PR after the merge, and
  for this deviation to be noted there. That PR marks P2-08 and P2-09 fixed and adds what
  stayed open as P2-18 to P2-20.
- Eval E4 (a Codex PASS at the head) was not met. James waived it for PR 30 on 2026-12-23
  ("Remove guard, waive"); the record is a comment on the PR.
- The merge is `401e400`.
