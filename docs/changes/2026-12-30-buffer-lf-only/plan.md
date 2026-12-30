---
change: 2026-12-30-buffer-lf-only
status: accepted
track: T1
intent: ./intent.md
linear: APPS-101
---
# Plan: no save writes a stray carriage return, and common input is converted to LF

Input: `intent.md` in this folder. Base: `main` at `e64f8c1`, where 227 tests ran on the
same code (PR 33, head `2da63aa`; the commit after it changed documents only).

## Decisions, most likely to change first
1. **Where the conversion lives.** Before the text reaches AppKit's own change, not at each
   caller and not after the fact:
   - The app's own writes: `EditorController.init`, `setTextProgrammatic` and the private
     `replace` (which `replaceRangeUndoable` forwards to) convert their argument. These are
     the only three places in `NoteClarity/` that write the text view's text directly (a
     search for `textStorage?.replaceCharacters` and `.string = ` finds 3; eval E6 keeps
     that count).
   - What AppKit inserts through three methods of `CodeTextView` is converted there, first,
     before `super` is called. AppKit has other entry points, which are not intercepted
     (decision 5). The three: `insertText` (typing, a committed input
     method), `setMarkedText` (an input method's text in progress, whose relative
     selection moves with the conversion) and `readSelection(from:type:)` (paste, and by
     AppKit's documentation a drop and a system service).
   The first version of this plan converted in the delegate's `shouldChangeTextIn` by
   refusing the change and making it again. Codex round 1 showed that is unsafe: AppKit
   goes on with the ranges it had. See Deviations.
2. **Find and Replace counts from the buffer.** `replacementText(for:)` returns converted
   text, so the caret after Replace and the in-selection scope after Replace All are
   measured on what the buffer holds.
3. **Old drafts (James, 2026-12-30: "Move the positions").** `restoreSession` converts a
   draft's text as now. When the text changed, each saved bookmark line and the cursor
   offset are moved to the same place in the converted text by two functions on
   `LineEnding`, computed from the draft's own text with today's line counting. A draft
   without a CR is not touched.
4. **Not done.** Positions saved by builds before PR 33 for clean files stay as recorded in
   P2-23: that needs the old line counting, which this does not bring back.
5. **The save is the guard (James, 2026-12-30: "Guard the save").** `AppState.write`
   converts the text to LF before the document's line ending is applied, so a carriage
   return that reached the buffer any other way is not written as it is. This replaces,
   for saves, PR 33's rule that a lone CR in the buffer is copied; `LineEnding.serialize`
   itself is unchanged. The entry conversions of decision 1 stay: they keep the buffer
   right while editing for the common paths. Entry points not converted, by Codex's
   tests on the built app in round 2: the accessibility setters for the value and the
   selected text, pasteboard types other than plain text (RTF), and the two
   text-checking replacement methods. The list is not known to be complete; that is why
   the guard is at the save. Until a reload, a lone CR from such a path is a line break
   on screen that the line count does not see.
6. **Convert first (James, 2026-12-30: "Convert first").** Before one of the app's own
   edits acts on a buffer that holds a carriage return, the whole buffer is converted as
   one undoable change: `EditorController.convertCarriageReturnsInBuffer`, called by the
   private `replace` (plugins, replace all) and by Find and Replace before it looks for
   matches. The selection, the bookmarks, the range of the edit and the Find scope move to
   the same text. It does nothing while an input method's text is in progress; Find and
   Replace then beeps and makes no replacement. Reason: converting a piece of text beside
   unconverted text joined two line endings into one or split one into two (Codex rounds 2
   and 3). A search for a carriage return in such a buffer finds nothing, because the
   buffer has just been converted.

## The write paths, from a search of the code (10)
| # | Path | Where | What a test drives |
|---|---|---|---|
| 1 | Initial text of an editor | `EditorController.init` | `testProgrammaticTextHoldsNoCarriageReturn`, the initializer itself |
| 2 | Reload | `setTextProgrammatic` | same test, the function itself |
| 3 | Undoable replacement (plugins, Find and Replace, replace all) | `replace`, through `replaceRangeUndoable` | `testAnUndoableReplacementHoldsNoCarriageReturn`, the two Replace tests |
| 4 | Typing and a committed input method | `CodeTextView.insertText` | `testTextInsertedIntoTheEditorHoldsNoCarriageReturn`, the method itself |
| 5 | An input method's text in progress | `CodeTextView.setMarkedText` | same test, the method itself, then the commit |
| 6 | Paste, drop, system services | `CodeTextView.readSelection(from:type:)` | `testTextReadFromAPasteboardHoldsNoCarriageReturn`, the method itself with one and with two selections. `paste`, a real drag and a real Services call are not driven |
| 7 | Tab as spaces | `CodeTextView.insertTab` | inserts spaces only; no test |
| 8 | Autocomplete | AppKit, words taken from the buffer | no CR to insert once 1 to 6 hold; no test |
| 9 | Undo and redo | AppKit, replays earlier buffer text | `testUndoAfterAConvertedInsertRestoresTheTextBefore`: undo after a converted replacement, undo and redo of an LF one. Redo of text that arrived through rows 4 to 6 is not driven |

| 10 | Anything else AppKit inserts | not converted on entry (decision 5) | `testSaveWritesOnlyTheDocumentsLineEnding`: the save converts it |

Dictation was not driven; it is expected to arrive through rows 4 and 5. `NSText`'s inherited
`replaceCharacters(in:with:)` on the view would bypass all of this; nothing in the app
calls it.

Rows 7 and 8 have no test and say why. The count of 10 is of rows in this table; the search
behind it is the one for direct writers (3) plus the overrides in `CodeTextView.swift`.
The tests call the methods the last column names; none is an end-to-end run of the app.

## Files that change
- `NoteClarityTests/BufferLFTests.swift` (new): twelve tests, eight red on `e64f8c1` and
  four controls. It uses only API that exists on `e64f8c1`, and the `expect` and `need`
  helpers of `TextFidelityTests`, so `check-red.sh` can run it against that commit.
- `NoteClarityTests/TextModelTests.swift`: one test of the function that moves a position,
  added with the fix because it names new API.
- `NoteClarity/Editor/EditorController.swift`: decisions 1.
- `NoteClarity/Search/Search.swift`: decision 2.
- `NoteClarity/Models/TextModel.swift` and `NoteClarity/App/AppState.swift`: decision 3, and
  decision 5 in `write`.
- `NoteClarity/Editor/CodeTextView.swift`: the three entry points of decision 1, and `paste`
  reads through `readSelection` so it keeps AppKit's handling of several selections.
- `docs/reviews/2026-12-22-adversarial-review.md`: P2-21, P2-22 and P2-25 marked fixed.
- `README.md`: only if a sentence there becomes false.

## Steps
1. Tests → verify: `check-red.sh` exits 0 (eight red at a behaviour assertion, four controls
   pass, on `e64f8c1`). If a test cannot be made to fail there, stop and report it: the
   finding is then not as read.
2. The three controller functions and the three `CodeTextView` entry points → verify: the
   six buffer tests pass.
3. Find and Replace → verify: the two Replace tests pass.
4. Draft positions → verify: the old-draft test and the `TextModelTests` test pass.
5. Findings list → verify: E5.
6. All evals, then PR, Codex review, merge. Budget 8 rounds.

## Proof
Each line is an eval row: P1 red check (E1), P2 the new class passes with all twelve run
(E2), P3 the full suite with a floor (E3), P4 the plugin contract (E4), P5 the findings
list (E5), P6 the count of direct writers (E6), P7 Codex (E7).

## Deviations
- **The delegate approach is gone (Codex round 1 on PR 34, one P1 and one P2).** Refusing
  AppKit's change in `shouldChangeTextIn` and making it again converted deleted text beside
  a second selection, could raise a range exception, and committed an input method's text
  twice. The conversion moved to the three `CodeTextView` entry points, before AppKit
  starts. The first version's statement that the tests had settled this was wrong: its
  pasteboard test used one selection only.
- **Convert first (Codex round 3, P2).** See decision 6. Its cases are inside the accepted
  tests; no test was added.
- A bookmark saved on a line the draft does not have is dropped when positions are moved
  (round 1, P2): it pointed at nothing, and moving it could overflow.
- The tests gained cases inside the eleven accepted tests (two selections, an input
  method, a regex Replace All in a scope, redo, out-of-range bookmarks); no test was added
  or renamed, so no evals row changed.
- **The promise is narrowed and the save guards it (Codex round 2, P2-2).** See decision
  5. One test is added for it, so the evals were reopened: twelve tests, eight red.
- `README.md`: the line-endings row now says the save converts what is left. The first
  version of this line said it did not change.
