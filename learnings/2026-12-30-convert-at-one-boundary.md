# Convert at one boundary, not on the way in

**Date:** 2026-12-30 · **Project:** NoteClarity (PR 34, APPS-101)

## Problem
Three findings said a carriage return could reach the editor buffer and then be written to
the file (P2-21, P2-22) or shift a restored draft's positions (P2-25). The first fix
tried to convert CRLF and CR to LF wherever text enters the buffer. It did not pass
review. Four Codex rounds each found new defects in the conversion code.

## Approach that worked
1. **Say what the harm is, and guard where it happens.** The harm was a stray carriage
   return in the saved file, not one in the buffer. One conversion of the whole text at
   the save (`LineEnding.textForSave`, called from `AppState.write`) removes it when the
   converted file would read back as the same text (point 4), and
   because it converts everything at once there is no unconverted text beside it.
2. **Do the same at the other boundary.** A draft is converted when it is restored;
   `restoreSession` now moves the saved cursor and bookmarks through the same conversion
   (`LineEnding.offsetAfterNormalizing`, `lineNumbersAfterNormalizing`).
3. **Leave the middle alone.** `EditorController.swift`, `CodeTextView.swift` and
   `Search.swift` are unchanged by PR 34; its eval E6 checks that.
4. **Check the output the way a reader will read it.** A conversion can change the number
   of bytes, and `FileEncoding.decode` counts zero bytes by position. When the buffer
   holds a CR and both candidates can be encoded, `textForSave` compares their detected
   encodings and LF-normalized decoded texts. If either differs, it keeps the previous
   serialization. `write` repeats the check whenever it changes encoder.

## What did not work, and why
The change folder's `plan.md` (Deviations) has the detail. In short:
- **Refusing AppKit's change in the text view delegate and making it again converted.**
  AppKit continued with its existing ranges and deleted text beside a second selection.
- **Converting in each entry method** (`insertText`, `setMarkedText`, `readSelection`).
  AppKit has more entry points than these, so the buffer could still hold a carriage
  return, and then every conversion of a piece of text had to be right about the text
  beside it.
- **Converting the whole buffer before each of the app's own edits.** Every position the
  app remembers had to move with it: selections, bookmarks through undo, the Find scope
  and state, a plugin's caret.

## How to recognise this next time
- The invariant is about something a framework also writes to, and the framework's ways in
  cannot be listed with certainty.
- A fix converts part of a value while the rest may be unconverted.
- Each review round finds a new position, range or selection that the conversion forgot.

Then stop adding conversions and ask where the harm is observed. Convert the whole value
there, once.

## What is still open
P2-26 (APPS-102) and P2-27 (APPS-103) in `docs/reviews/2026-12-22-adversarial-review.md`.
PR 34 was merged on James's waiver after seven review rounds, without a Codex PASS.
