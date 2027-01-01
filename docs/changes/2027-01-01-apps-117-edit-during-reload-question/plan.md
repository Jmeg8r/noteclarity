---
change: 2027-01-01-apps-117-edit-during-reload-question
status: accepted
track: T1
intent: ./intent.md
linear: APPS-117
---
# Plan: a reload replaces the text if it differs when the reload is applied

## Files that change
- `NoteClarity/App/AppState.swift`, `handleExternalChange`, in the branch that applies Reload. The
  first comparison, `textChanged`, is still what the question is asked with.
  - If `textChanged` is true, the text is replaced as before this change.
  - Otherwise the file's text is compared with `document.currentText` again, by UTF-8 bytes. If they
    differ, the file's text is put back with the editor's undoable replacement. If the text then
    still differs, it is replaced as in the first case. The tab's marks (bookmarks and changed
    lines) are set to what they were before the question.
- `NoteClarityTests/EditDuringReloadQuestionTests.swift`: new, eleven tests; six are in `check-red.sh`. Each makes the tab unsaved
  first, so that the question is asked, and answers it through `askReload`.
  - Fail before the fix, each with an edit made inside the question and the answer Reload: the file
    was rewritten with other line endings and the same text; the file was rewritten in another
    encoding with the same text; the Reload command with other line endings and the same text. Each
    checks that the tab's text is the file's text and that the tab counts as saved.
  - Controls, pass before and after: Reload without an edit takes the file's line endings and the
    tab counts as saved; Keep Mine after an edit keeps the edit and the tab counts as unsaved; Reload
    after an edit, when the file's text differed from the start, shows the file's text.
- `docs/changes/2027-01-01-apps-117-edit-during-reload-question/check-red.sh`: runs the six tests
  against `de1c01a`.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-37, and add P2-39 for the case this
  change leaves: an edit made while the reload question is open is discarded by Reload without
  having been named in the question.

## Order of work
1. The tests and `check-red.sh`, as their own commit. → verify: `check-red.sh` (three fail on
   behaviour, three controls pass, against `de1c01a`)
2. The fix. → verify: the class, then the full suite
3. The documents, and a Linear issue for P2-39. → verify: the text check in evals.md
4. Pull request, forge gate, Codex (budget 8 rounds).

## Risks
- An edit a plugin makes in `document.opened` or while the question is open is discarded by Reload.
  Before, when the texts were the same at the first comparison, it stayed in the tab, marked as
  saved. The question says
  that unsaved changes will be discarded only if the tab was unsaved when the question was built.
- The comparison can read the whole text once more, each time a reload is applied.

## Agent pattern
none

## Proof
- P1: the tests that describe the finding fail on `de1c01a`, on behaviour, and the controls pass there.
- P2: all new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list marks P2-37 and lists P2-39.
- P5: Codex passes the full pull request.

## Options not taken
- **Keep the edit and leave the tab unsaved.** The tab would have the file's encoding and line
  endings and other text after the user chose Reload, and the question may have said that unsaved
  changes will be discarded.
- **Stop the reload if the text changed after the question was built,** as APPS-116 does for a save.
  The outside change would stay unanswered and could be asked about again while the file and the
  tab still differ, and a plugin that keeps editing could keep the question coming back. It is the answer to P2-39 if James wants one.
- **Ask again.** Same objection.

## Deviations
From Codex round 1 on PR 49:
- **The first fix replaced `textChanged` by the new comparison.** If the file's text differed from
  the start and an edit during the question made the tab equal to it, Reload then skipped the
  replacement, which is also what clears the marks of unsaved lines, and the saved tab kept orange
  marks. The condition is now `textChanged` or the new comparison. Tested by
  `testReloadClearsTheUnsavedMarksWhenAnEditMadeTheTextEqualToTheFile`, which is not in
  `check-red.sh` because it passes on `de1c01a`.
- A test covers the byte comparison: the text changes only from a composed to a decomposed "é".
- The option "stop the reload" said the question would come back; it says "could" now.

From Codex round 2 on PR 49:
- **Replacing the text drops every mark, bookmarks too.** When the texts were the same at the first
  comparison, a bookmark set before the question was kept on `de1c01a` and lost once the new
  comparison made Reload replace the text. The bookmarks are now taken before the question in that
  case and put back after the replacement: the text put back is the one they were set on. Tested by
  `testReloadKeepsABookmarkWhenOnlyLineEndingsDifferedAndTheTextChangedDuringTheQuestion`.
- **The new comparison was skipped when the texts differed from the start,** because it came second
  in the condition. It is made first now, as R1 says.
- Not changed: such a replacement also clears the undo history, as every reload that replaces the
  text does.

From Codex round 3 on PR 49, a change of design:
- **Three rounds each found something else that replacing the whole text resets or leaves stale** in
  the one case this change adds: the marks of unsaved lines, the bookmarks, then Markdown Preview
  and word completion, which are not told of such a replacement. The case is an edit made since the
  first comparison, so it is now taken back as an edit: the editor's undoable replacement, which
  goes the way every edit goes. The marks are set to what they were before the question, because
  the text is again the one they were made on. The bookmark handling of round 2 is part of that.
- The whole-text replacement is used in the new case only if the editor refuses the edit. Tested by
  `testReloadShowsTheFileWhenTheEditorRefusesEdits`.
- The undo history is kept in the new case. Tested by
  `testReloadKeepsTheUndoHistoryWhenItTakesAnEditBack`. This replaces the "Not changed" line of
  round 2.
- When the texts differed at the first comparison, the branch is as on `de1c01a`. Intent has this
  as R2.
- What round 3 found about Markdown Preview and word completion holds for every reload that
  replaces the text, before this change too. It is P2-40 in the findings list (APPS-120).
