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
- `NoteClarityTests/FileFidelityTests.swift`: three tests.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark the two findings fixed.

## Order of work
1. James accepts evals.md.
2. Red commit, subject starting `test(save-as): red`: the three tests, failing.
3. Fix commit:
   - `saveAs` remembers the binding and the mixed-endings flag before it reviews the document's
     own file, and puts both back whenever the write then fails, also when the path is the same.
   - `activate(_:openedAs:)` shows the tab only if it followed the file. A tab that sat at that
     name becomes an untitled copy: it keeps its text as unsaved and has no name, file or
     watcher left (round 1; before that it was only told). If the tab cannot follow
     (the file is over the open limit, or cannot be read), nothing is activated and a message
     says why.
   - A tab counts as the owner of a file only if it read that very file (device and inode), or
     has no record of what it read. A tab that merely sits at the path does not block the tab
     whose file was moved there.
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

## Review budget
Codex rounds: 8. This is a new change on merged code, so the count starts at 1.

## Deviations
none yet
