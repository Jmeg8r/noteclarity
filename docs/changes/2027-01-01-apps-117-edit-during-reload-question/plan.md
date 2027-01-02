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
The first plan was to put the file's text back into the tab when it differed as Reload was applied.
It was built twice and reviewed in four rounds on PR 49:
- Rounds 1 to 3: the text was replaced as a whole.
- Round 4: the text was put back as an undoable edit.

Each round failed on what putting the text back did to other state of the editor. The findings and
the answers are in the verdicts posted on PR 49 (comments 44710, 44714, 44723 and 44734) and in the
note on the first change of design (comment 44732). None of that code is in this change.

After round 4 James decided the design of this plan ("Keep the edit"): the text is not put back. In
the case of R1 the tab keeps its text, and counts as unsaved if its text differs when Reload is
applied. The fix is one line, and the editor is not touched.
- intent.md was rewritten: R1 is the new outcome, and R2 says that the other case is as before.
- `testReloadClearsTheUnsavedMarksWhenAnEditMadeTheTextEqualToTheFile` was written after round 1 and
  stays, for R2.
- P2-39 and P2-40 in the findings list were found on the way and are not fixed here.

From Codex round 5 on PR 49:
- Two sentences were narrowed: the one above about R1, which lacked "if its text differs", and the
  entry for P2-40, which now says the rebuild is scheduled when word completion is on.
- An older comment in the Reload branch said that reloading matches the file completely. It now
  says what the branch does.

From Codex round 6 on PR 49:
- The record of rounds 1 to 4 in this section described the findings on the earlier designs, and one
  sentence described one of them wrongly. The record is cut down to the lines above; the detail is
  in the comments named there.
