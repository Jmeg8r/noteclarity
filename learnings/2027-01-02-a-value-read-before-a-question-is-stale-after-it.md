# A value read before a question is stale after it

**Date:** 2027-01-02 · **Project:** NoteClarity (PR 48, APPS-116; PR 49, APPS-117)

## Problem
Two places read the tab's text, asked the user a question, and then acted on what they had read
before. If a plugin changed the text in between, the tab could be marked as saved while it held text
that was not in the file (P2-36 in `write`, P2-37 in `handleExternalChange`, both in
`AppState.swift`). A modal question lets queued plugin work run, and asking about reload also makes
the tab active and sends `document.opened`.

## Approach that worked
1. **Find the read, the question and the use.** In `write` the text was taken before the question
   about characters the encoding cannot hold, and written after it. In `handleExternalChange`
   `textChanged` was worked out before the reload question, and decided after it whether the text
   was replaced.
2. **Compare again after the question, by UTF-8 bytes.** Swift's `==` calls a composed and a
   decomposed "é" equal. Each pull request has a test in which that is the only difference.
3. **Answer the question in tests with a closure that first changes the text.** The reload question
   was already replaceable (`askReload`). The encoding question was not, so PR 48 made it replaceable
   (`askUnencodableSave`) in a commit of its own, and `check-red.sh` runs the red tests against that
   commit.
4. **Save (PR 48):** if the text differs after the answer "Convert to UTF-8" or "Save Lossy", the
   save stops. Nothing is written, the save reports failure, and a message says why if a main window
   is open.
5. **Reload (PR 49):** if the texts were the same before the question and differ as Reload is
   applied, the tab keeps its text and counts as unsaved. One line:
   `document.isDirty = !textChanged && !diskText.utf8.elementsEqual(document.currentText.utf8)`.

## What took the review rounds
PR 49 passed Codex in round 7 of 8. The first plan for the reload was to put the file's text back
into the tab, and it was built twice:

| Round | How the text was put back | What the round found |
|---|---|---|
| 1 | whole-text replacement, decided by the new comparison alone | a saved tab could keep marks of unsaved lines |
| 2 | whole-text replacement, decided by the old comparison or the new one | bookmarks set before the question were lost |
| 3 | the same, restoring bookmarks when the texts were the same before the question | no `document.changed` was sent, so Markdown Preview could show the old text |
| 4 | an undoable edit, with whole-text replacement as a fallback | five P2s, among them bookmarks lost after Undo |

After round 4 James chose the design of step 5. Rounds 5 and 6 found no defect in that line. They
failed on sentences.

Sentences cost rounds in both pull requests:
- PR 48, two rounds: a line under "Not in this change" said what the app does in a case the change
  leaves out. The line and its correction each left a case out. It passed when the line only named
  the case.
- PR 49, round 6: the plan's record of the designs that had been dropped described one of their
  findings wrongly. It passed when the record was cut down to what was built and decided, with the
  detail left in the verdicts on the pull request.

## What was left out on purpose
- **Putting the file's text back on Reload when the texts were the same before the question.** Every
  way tried changed other state of the editor.
- **Writing the new text under the old answer on save.** "Save Lossy" was an answer about the text
  the save had taken.
- **Asking again.** A plugin that keeps changing the text could keep the question coming back.

## The rule
When a flag says something false, correct the flag. Change the state it describes only if the
requirement is about that state.

And for the documents: under "Not in this change", name the case and describe nothing.

## What is still open
In `docs/reviews/2026-12-22-adversarial-review.md`: P2-39 (APPS-119) and P2-40 (APPS-120), found
while fixing P2-37, and P2-35 and P2-38 (APPS-115, APPS-118).
