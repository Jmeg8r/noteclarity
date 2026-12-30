---
change: 2026-12-30-buffer-lf-only
status: accepted
track: T1
author: james
accepted_by: james
linear: APPS-101
source: conversation
build: not-started
chatprd:
chatprd_pushed_at:
chatprd_pushed_sha256:
chatprd_review:
chatprd_review_status:
chatprd_review_attempts: 0
risk: medium
risk_reason: "A carriage return in the buffer is written into the file beside the document's own line ending, and a restored bookmark or cursor can point at the wrong place."
touches:
  - NoteClarity/Search/Search.swift
  - NoteClarity/Editor/
  - NoteClarity/App/AppState.swift
  - NoteClarityTests/
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-30-buffer-lf-only/
---
# Intent: no save writes a stray carriage return, and a draft keeps its positions

Source: three open findings in `docs/reviews/2026-12-22-adversarial-review.md`, left open
by PR 33 (James, 2026-12-30: "Start that change").

## Problem
The editor buffer is meant to hold LF only; the document's line ending is applied on save.
PR 33 closed the plugin writes. Three ways in remain:

1. **P2-21** Find and Replace inserts the replacement as typed, and a regex template as
   expanded (`Search.swift`, `replaceCurrent` and `replaceAll`). A replacement that holds a
   CR, or a captured group that does, puts it in the buffer.
2. **P2-22** Text inserted directly into the editor is not converted. Only `paste`
   converts it (`CodeTextView.swift`, `insertText` and `paste`).
3. **P2-25** A draft whose text holds a CR is normalized again when it is restored, and its
   saved bookmark lines and cursor offset are applied unchanged (`AppState.swift`,
   `restoreSession`). A CR turned into an LF adds a line; a CRLF turned into an LF removes a
   unit. The positions then point somewhere else.

All three were read in the code on `main` at `e64f8c1`. Codex calculated P2-25 in memory.
None has been reproduced by a test or in a running app.

What it costs: a later save writes the stray CR into the file beside the document's own
line ending, and a restored draft can open with its bookmark or cursor in the wrong place.

## Proposed outcome
*Narrowed twice by James on 2026-12-30. The first version promised that no path leaves a
carriage return in the buffer. After Codex round 2 on PR 34 ("Guard the save") the promise
moved to the save, with conversion on entry for common input. After round 4 ("Strip it
back") the conversion on entry was dropped: four rounds had each found new defects in
code that converts part of the text beside text that is not converted.*

No save writes a carriage return that is not the document's own line ending, whatever put
it in the buffer. The whole text is converted once, when the file is saved, and every
line ending in the buffer is kept as one line ending in the file.

One exception, by a check made at each save (James, 2026-12-30: "Read-back check"): the
converted text is written only when reading the file back would give the same text as
reading back what a save wrote before this change. The app's encoding detection counts
zero bytes by position, so the same text one byte shorter can be read as another encoding
or as other characters. When the two would not read back alike, the text is saved as it
is in the buffer, as before this change. Examples: a UTF-8 text with a NUL next to a
CRLF, and a BOM-less UTF-16 file too short to be recognised once converted.

A draft restores with its bookmarks and cursor on the text they were saved on, whether or
not it holds a carriage return.

The buffer itself is not converted. A carriage return that Find and Replace, typed or
inserted text puts there stays until the file is saved and opened again. Until then a
lone one is a line break on screen that the line count does not see, as on `main` today.

## Affected users and systems
- Anyone who replaces text with Find and Replace, types or dictates into the editor, or
  has text inserted by a system service.
- `Search.swift`, `CodeTextView.swift`, `EditorController.swift`, and the draft save and
  restore in `AppState.swift`.
- The plugin API is not affected: its three writes already convert (PR 33).

## Constraints
- A file's own line ending and its mixed-endings question (PR 28) do not change.
- Undo still restores the text as it was before each change.
- Overwrite mode and the autocomplete popup behave as they do now.
- The session file's format does not change; the build in `/Applications` must still read
  a session this build writes (PR 33, spec C2).
- Each new regression test that uses existing API is seen failing at an assertion about
  behaviour on `e64f8c1` first. Controls pass there. Tests of API this change adds are
  added with that API.

## Out of scope
- Positions saved by builds before PR 33 (findings P2-23, an accepted limit).
- The message when a file gains a byte-order mark after the last window has closed
  (P2-24, an accepted limit).
- Showing or editing a carriage return as a visible character.
- The other open findings: P2-10 to P2-20.

## Success signals
- A test opens an LF, a CRLF and a CR file, puts CRLF and lone CRs into the buffer past
  every conversion, saves, and finds only the document's own line ending in the bytes,
  one for each line ending in the buffer. The same test saves after a Replace whose
  replacement holds CRLF and CR, and after text holding CRLF is inserted directly after a
  lone CR. Fails on `e64f8c1`.
- A test restores a draft that holds carriage returns, with a bookmark and a cursor set,
  and finds both on the same text in the restored tab's editor. Fails on `e64f8c1`.
- Two controls pass on `e64f8c1` too: text without a carriage return is saved as before,
  and a draft without one keeps its positions.
- `bash Scripts/test.sh` ends with `** TEST SUCCEEDED **` and runs more tests than the 227
  that ran on the code now on `main` (a tripwire on the count, not a proof).

## Open questions
- Which paths write into the buffer, and where a conversion on entry belongs. *No longer
  asked (James, 2026-12-30, "Strip it back"):* nothing is converted on entry.
- What to do with a draft that already holds a CR when this build restores it. *Answered
  (James, 2026-12-30, "Move the positions"):* restore converts the text and moves each
  saved bookmark and cursor to the same text in the converted draft.
