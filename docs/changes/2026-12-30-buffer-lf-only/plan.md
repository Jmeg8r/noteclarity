---
change: 2026-12-30-buffer-lf-only
status: accepted
track: T1
intent: ./intent.md
linear: APPS-101
---
# Plan: the editor buffer holds no carriage return

Input: `intent.md` in this folder. Base: `main` at `e64f8c1`, where 227 tests ran on the
same code (PR 33, head `2da63aa`; the commit after it changed documents only).

## Decisions, most likely to change first
1. **Where the conversion lives.** In the functions every write passes, not at each caller:
   - `EditorController.init`, `setTextProgrammatic` and `replaceRangeUndoable` convert
     their own argument. These are the only three places in `NoteClarity/` that write the
     text view's text directly (a search for `textStorage?.replaceCharacters` and
     `.string = ` finds 3; eval E6 keeps that count).
   - Changes that AppKit makes itself (typing, an input method, dictation, a drop, a
     system service) pass `textView(_:shouldChangeTextIn:replacementString:)`. The
     controller's delegate refuses a replacement that holds a CR and makes the same change
     with the converted text.
   I have not confirmed that AppKit calls that delegate method for a drop or a service.
   The tests decide. If one of those paths does not pass it, that path gets its own
   override in `CodeTextView`, and this plan records it under Deviations.
2. **Find and Replace counts from the buffer.** `replacementText(for:)` returns converted
   text, so the caret after Replace and the in-selection scope after Replace All are
   measured on what the buffer holds.
3. **Old drafts (James, 2026-12-30: "Move the positions").** `restoreSession` converts a
   draft's text as now. When the text changed, each saved bookmark line and the cursor
   offset are moved to the same place in the converted text by one function on
   `LineEnding`, computed from the draft's own text with today's line counting. A draft
   without a CR is not touched.
4. **Not done.** Positions saved by builds before PR 33 for clean files stay as recorded in
   P2-23: that needs the old line counting, which this does not bring back.

## The write paths, from a search of the code (9)
| # | Path | Where | Covered by |
|---|---|---|---|
| 1 | Initial text of an editor | `EditorController.init` | `testProgrammaticTextHoldsNoCarriageReturn` |
| 2 | Reload and restore | `setTextProgrammatic` | same test |
| 3 | Undoable replacement (plugins, Find and Replace, replace all) | `replaceRangeUndoable` | `testAnUndoableReplacementHoldsNoCarriageReturn`, the two Replace tests |
| 4 | Typing, input method, dictation | `CodeTextView.insertText` | `testTextInsertedIntoTheEditorHoldsNoCarriageReturn` |
| 5 | Paste | `CodeTextView.paste` (already converts) | `testTextReadFromAPasteboardHoldsNoCarriageReturn` |
| 6 | Drop and system services | AppKit, `readSelection(from:type:)` | same test, with its own pasteboard |
| 7 | Tab as spaces | `CodeTextView.insertTab` | inserts spaces only; no test |
| 8 | Autocomplete | AppKit, words taken from the buffer | no CR to insert once 1 to 6 hold; no test |
| 9 | Undo and redo | AppKit, replays earlier buffer text | `testUndoAfterAConvertedInsertRestoresTheTextBefore` |

Rows 7 and 8 have no test and say why. The count of 9 is of rows in this table; the search
behind it is the one for direct writers (3) plus the overrides in `CodeTextView.swift`.

## Files that change
- `NoteClarityTests/BufferLFTests.swift` (new): eleven tests, seven red on `e64f8c1` and
  four controls. It uses only API that exists on `e64f8c1`, and the `expect` and `need`
  helpers of `TextFidelityTests`, so `check-red.sh` can run it against that commit.
- `NoteClarityTests/TextModelTests.swift`: one test of the function that moves a position,
  added with the fix because it names new API.
- `NoteClarity/Editor/EditorController.swift`: decisions 1.
- `NoteClarity/Search/Search.swift`: decision 2.
- `NoteClarity/Models/TextModel.swift` and `NoteClarity/App/AppState.swift`: decision 3.
- `NoteClarity/Editor/CodeTextView.swift`: only if a path needs its own override.
- `docs/reviews/2026-12-22-adversarial-review.md`: P2-21, P2-22 and P2-25 marked fixed.
- `README.md`: only if a sentence there becomes false.

## Steps
1. Tests → verify: `check-red.sh` exits 0 (seven red at a behaviour assertion, four controls
   pass, on `e64f8c1`). If a test cannot be made to fail there, stop and report it: the
   finding is then not as read.
2. The three controller functions and the delegate → verify: the six buffer tests pass.
3. Find and Replace → verify: the two Replace tests pass.
4. Draft positions → verify: the old-draft test and the `TextModelTests` test pass.
5. Findings list → verify: E5.
6. All evals, then PR, Codex review, merge. Budget 8 rounds.

## Proof
Each line is an eval row: P1 red check (E1), P2 the new class passes with all eleven run
(E2), P3 the full suite with a floor (E3), P4 the plugin contract (E4), P5 the findings
list (E5), P6 the count of direct writers (E6), P7 Codex (E7).

## Deviations
- None from the decisions. The open point of decision 1 is settled by the tests: text
  given to `insertText` and to `readSelection(from:type:)` both passed the delegate
  method, so `CodeTextView.swift` did not change. A real drag and a real Services call
  were not driven; the pasteboard test stands in for both.
- `README.md` did not change: its sentence that the buffer is LF internally is now true
  for every write path in the table above.
