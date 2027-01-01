---
change: 2027-01-01-apps-117-edit-during-reload-question
status: accepted
track: T1
intent: ./intent.md
linear: APPS-117
---
# Plan: a reload does not mark a tab as saved while it holds text that is not in the file

This is the plan as built after Codex round 4 on PR 49. What was planned and tried before is under
Deviations.

## Files that change
- `NoteClarity/App/AppState.swift`, `handleExternalChange`, in the branch that applies Reload: one
  line. `document.isDirty = false` becomes: unsaved if `textChanged` is false and the file's text
  differs from `document.currentText` by UTF-8 bytes. Against `de1c01a` the file differs in that
  line and in comments only.
- `NoteClarityTests/EditDuringReloadQuestionTests.swift`: new, nine tests. Each makes the tab unsaved
  first, so that the question is asked, and answers it through `askReload`.
  - Fail before the fix, each with an edit made inside the question and the answer Reload: the file
    was rewritten with other line endings and the same text; the file was rewritten in another
    encoding with the same text; the Reload command with other line endings and the same text. Each
    checks that the tab counts as unsaved, keeps the later text, and has the file's line endings or
    encoding.
  - Controls, pass before and after: Reload without an edit takes the file's line endings and the
    tab counts as saved; Keep Mine after an edit keeps the edit and the tab counts as unsaved; Reload
    after an edit, when the file's text differed from the start, shows the file's text.
  - Three more, not in `check-red.sh`: an edit that only decomposes a character leaves the tab
    unsaved; closing the tab after such a reload asks; and, for R2, a reload whose text differed from
    the start clears the marks of unsaved lines even if an edit made the text equal to the file.
- `docs/changes/2027-01-01-apps-117-edit-during-reload-question/check-red.sh`: runs six of the tests
  against `de1c01a`.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-37, and add P2-39 and P2-40, which were
  found on the way and are not fixed here.

## Order of work
1. The tests and `check-red.sh`, as their own commit. → verify: `check-red.sh` (three fail on
   behaviour, three controls pass, against `de1c01a`)
2. The fix. → verify: the class, then the full suite
3. The documents, and Linear issues for P2-39 and P2-40. → verify: the text check in evals.md
4. Pull request, forge gate, Codex (budget 8 rounds).

## Risks
- After the answer Reload, the tab can hold text that is not in the file, with the file's encoding
  and line endings, and count as unsaved. The question may have said that unsaved changes will be
  discarded.
- The comparison can read the whole text once more, when a reload is applied and the texts were the
  same at the first comparison.

## Agent pattern
none

## Proof
- P1: the tests that describe the finding fail on `de1c01a`, on behaviour, and the controls pass there.
- P2: all new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list marks P2-37 and lists P2-39.
- P5: Codex passes the full pull request.

## Options not taken
- **Put the file's text back.** Built twice and given up after four review rounds; see Deviations.
- **Stop the reload if the text changed after the question was built,** as APPS-116 does for a save.
  The outside change would stay unanswered and could be asked about again while the file and the
  tab still differ.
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

From Codex round 4 on PR 49, a second change of design, decided by James ("Keep the edit"):
- **Round 4 found five more P2s**, four of them in what the undoable replacement does to other
  state of the editor: bookmarks after Undo, one more `document.changed`, the word cache, and what
  the plan said about undo.
- Every way of putting the file's text back touched other state of the editor. So the text is no
  longer put back. In the case of R1 the tab keeps its text, and counts as unsaved if its text
  differs when Reload is applied. The fix is one line, and the editor is not touched.
- Everything under rounds 1 to 3 above describes code that is no longer in this change. The tests
  for marks being put back, for the undo history and for an editor that refuses edits are gone with
  it. `testReloadClearsTheUnsavedMarksWhenAnEditMadeTheTextEqualToTheFile` stays, for R2.
- intent.md was rewritten: R1 is the new outcome, R2 as before.
- The entry for P2-40 in the findings list names the replacement it is about and its two effects.

From Codex round 5 on PR 49:
- Two sentences were narrowed: the one above about R1, which lacked "if its text differs", and the
  entry for P2-40, which now says the rebuild is scheduled when word completion is on.
- An older comment in the Reload branch said that reloading matches the file completely. It now
  says what the branch does.
