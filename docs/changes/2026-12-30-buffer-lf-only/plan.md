---
change: 2026-12-30-buffer-lf-only
status: accepted
track: T1
intent: ./intent.md
linear: APPS-101
---
# Plan: no save writes a stray carriage return, and a draft keeps its positions

Input: `intent.md` in this folder. Base: `main` at `e64f8c1`, where 227 tests ran on the
same code (PR 33, head `2da63aa`; the commit after it changed documents only).

This is the third design of this change. The first two are under Deviations.

## Decisions
1. **The save converts the whole text (James, 2026-12-30: "Guard the save").**
   `AppState.write` converts the buffer's text to LF before the document's line ending is
   applied. One conversion of the whole text, so nothing beside it is left unconverted:
   every CRLF and every lone CR in the buffer is one line ending in the file. The
   conversion is `LineEnding.textForSave`, a function without side effects. It uses the
   converted text only when the file would read back as the same text (James, 2026-12-30:
   "Read-back check"): the converted text and the buffer as it is are both encoded with
   the encoder the save will use and decoded with `FileEncoding.decode`, as a read would;
   the detected encodings and the LF-normalized texts must both be equal, or the buffer is
   serialized as it is, which is what a save wrote before this change. `write` asks again
   for each encoder it turns to: the document's, the marked form when a BOM-less file
   gains a mark, UTF-8 when the user converts, and the lossy one. While a text cannot be
   encoded there is nothing to compare; the question is asked again once the user has
   chosen. The check costs two encodes and two decodes of the text, only when the buffer
   holds a carriage return. This replaces, for saves, PR 33's rule that a lone CR in the buffer is
   copied; `LineEnding.serialize` itself is unchanged.
2. **A draft keeps its positions (James, 2026-12-30: "Move the positions").**
   `restoreSession` converts a draft's text as before. When the draft held a carriage
   return, the saved cursor offset and each bookmark line are moved to the same text by
   two functions on `LineEnding`, computed from the draft's own text. A bookmark on a line
   the draft does not have is dropped. A draft without a carriage return is not touched.
3. **Nothing is converted on entry (James, 2026-12-30: "Strip it back").**
   `EditorController.swift`, `CodeTextView.swift` and `Search.swift` are as on `main`. The
   buffer can hold a carriage return, from Find and Replace, typed or inserted text, or
   AppKit's own entry points. Until the file is saved and opened again, a lone CR is a
   line break on screen that the line count does not see, as on `main`.
4. **Not done.** Positions saved by builds before PR 33 for clean files stay as recorded in
   P2-23. The buffer is not changed by a save: after it, the buffer can still hold the
   carriage return the file no longer has.

## Files that change
- `NoteClarityTests/StrayCarriageReturnTests.swift` (new): four tests, two red on `e64f8c1`
  and two controls. It uses only API that exists on `e64f8c1`, so `check-red.sh` can run
  it against that commit.
- `NoteClarityTests/TextModelTests.swift`: one test of the two functions that move a
  position and one of `textForSave`, added with the fix because they name new API.
- `NoteClarity/App/AppState.swift`: decision 1 in `write`, decision 2 in `restoreSession`.
- `NoteClarity/Models/TextModel.swift`: `textForSave` (decision 1) and the two functions of
  decision 2.
- `README.md`: the line-endings row and the architecture note say what the buffer holds.
- `docs/reviews/2026-12-22-adversarial-review.md`: P2-21 and P2-22 answered at the save,
  P2-25 fixed.

## Steps
1. Tests → verify: `check-red.sh` exits 0 (two red at a behaviour assertion, two controls
   pass, on `e64f8c1`).
2. The save and the draft restore → verify: the four tests pass.
3. All evals, Codex review, merge. Budget 8 rounds; four are used.

## Proof
Each line is an eval row: P1 red check (E1), P2 the new class passes with all four run
(E2), P3 the full suite with a floor (E3), P4 the plugin contract (E4), P5 the findings
list (E5), P6 the three editor files are as on `main` (E6), P7 Codex (E7).

## Deviations
- **First design: convert in the delegate.** Refusing AppKit's change in
  `shouldChangeTextIn` and making it again deleted text beside a second selection and
  committed an input method's text twice (Codex round 1, one P1).
- **Second design: convert on entry, then also before each edit.** Conversion in
  `insertText`, `setMarkedText`, `readSelection`, the controller's writes and Find and
  Replace, a save guard for the AppKit entry points not intercepted (round 2), and a
  whole-buffer conversion before the app's own edits (round 3). Round 4 found five more
  P2s in it: a lost blank line at an insertion boundary, a plugin's caret, bookmarks
  dropped on undo, several selections collapsed, and stale Find state.
- **What the four rounds showed:** while the buffer can hold a carriage return, any code
  that converts part of the text has to be right about its neighbours and about every
  position the app remembers. Only a conversion of the whole text at one boundary avoids
  that, which is what decisions 1 and 2 are.
- The evals were reopened twice: for the save guard, and for this design.
- Round 5 found that converting could make a UTF-8 file with a NUL be read back as
  UTF-16. The save now goes through `textForSave`; its test is in `TextModelTests`, so
  the suite has 233 tests and no evals row changed.
- Round 6 found the first form of that check too weak: it compared the detected
  encodings only, and it was not asked again after the user chose UTF-8 or a lossy save.
  It now compares what a read gives back, for every encoder (decision 1).
