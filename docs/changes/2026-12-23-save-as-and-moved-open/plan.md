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
     is activated and a message says to close one of the two tabs (round 2; rounds 0 and 1 made
     the tab follow and took the name from the other tab).
   - The "open in another tab" check is as on `main`: any other tab that holds the file, by
     device and inode, by path or by link, blocks binding to it (round 2; before that a tab
     that merely sat at the path did not block).
   - `openDocument` looks for the tab that read the file, then the tab at the exact path, then
     a tab linked to it.
4. Full suite, PR, Codex review, merge. Mark P2-08 and P2-09 fixed in the findings list.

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

## Review budget
Codex rounds: 8. This is a new change on merged code, so the count starts at 1.

## Deviations
none yet
