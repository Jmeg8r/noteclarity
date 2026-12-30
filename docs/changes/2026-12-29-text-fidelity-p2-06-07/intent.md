---
change: 2026-12-29-text-fidelity-p2-06-07
status: accepted
track: T2
author: james
accepted_by: james
linear: APPS-90
source: conversation
build: not-started
chatprd: aaa558a1-b1a5-4191-b248-f97fbbe6ac15
chatprd_pushed_at: 2026-12-30T05:15:46.481Z
chatprd_pushed_sha256: 87387db5a1785e1d3c702868b274fac05bb479b43a6ae58013019285fc13e8f4
chatprd_review: 493d763a-97dd-4200-bdba-b74f957aea55
chatprd_review_status: ok
chatprd_review_attempts: 1
risk: high
risk_reason: "It changes which bytes a save writes for UTF-16 files and for text a plugin inserted; if it breaks, a save can add or change bytes the user never touched."
touches:
  - NoteClarity/Models/TextModel.swift
  - NoteClarity/PluginSystem/PluginInstance.swift
  - NoteClarity/App/AppState.swift
  - NoteClarity/UI/StatusBarView.swift
  - NoteClarity/UI/SettingsView.swift
  - NoteClarity/Editor/EditorController.swift
  - NoteClarity/Highlighting/LanguageRules.swift
  - NoteClarityTests/IntegrityRegressionTests.swift
  - README.md
  - NoteClarityTests/TextModelTests.swift
  - NoteClarityTests/PluginPolicyTests.swift
  - docs/reviews/2026-12-22-adversarial-review.md
---
# Intent: fix P2-06 and P2-07

## Problem
James, 2026-12-29, asked for work to start on the open P2s of
`docs/reviews/2026-12-22-adversarial-review.md`. Two of them change a file's bytes on save
without the user asking, and neither is marked fixed:

1. **P2-06** Text from a plugin goes into the editor as given. `setText`, `replaceSelection`
   and `insertAt` (`PluginInstance.swift`) do not convert line endings, while the editor
   buffer is meant to hold LF only (`LineEnding.normalizeToLF`, `TextModel.swift`). A plugin
   that inserts CRLF or CR text leaves carriage returns in the buffer, and the next save
   writes them into the file beside the document's own line ending.
2. **P2-07** A UTF-16 file with no byte-order mark gains one on save, even with no edits.
   `FileEncoding.decode` reads such a file as `.utf16le` or `.utf16be`, and `encodeExact`
   puts a mark in front of both.

Both were read in the code on `main` at `56e9ee4`. Neither has been reproduced by a test yet.

## Proposed outcome
Text a plugin writes into the editor is held as LF, like pasted text, and a save after it
writes the document's one line ending. The caret after
`replaceSelection` sits at the end of the inserted text.

A UTF-16 file opened without a byte-order mark is saved without one, and one opened with a
mark keeps it. Opening such a file and saving it unedited leaves its bytes identical. Two
exceptions: a file with mixed line endings gets the question PR 28 added first, as today,
and a save whose bytes could not be read back as the same encoding keeps the mark (spec R9).

## Affected users and systems
Anyone who saves a BOM-less UTF-16 file, or who runs a plugin that inserts text copied from a
CRLF source. The encoding menu and the saved session both store a `FileEncoding` value, so
both see any new value.

## Constraints
- CLAUDE.md section 3: opening and saving a file never loses bytes silently, and a decode
  counts as clean only if re-encoding gives identical bytes.
- A session file written by the current build must still restore.
- The plugin API declaration stays one contract: no change to `noteclarity.d.ts` unless both
  copies change together.
- Tests run only through `Scripts/test.sh`.

## Out of scope
P2-10 to P2-20, and everything the spec of `2026-12-23-p2-data-integrity` lists as not
promised. The plugin read calls (`getText`, `getSelection`) do not change; what they
return after a plugin write is now LF text. Find and Replace and typed input can still put a
carriage return in the buffer (P2-21, P2-22). Files with mixed line endings keep the question PR 28 added.

## Success signals
- A new test opens BOM-less UTF-16 LE and BE bytes, encodes the decoded text again, and gets
  the same bytes. It fails on `56e9ee4` and passes after the fix.
- A new test calls `setText`, `replaceSelection` and `insertAt` from a plugin with CRLF and
  lone CR text and finds no carriage return in the buffer. It fails on `56e9ee4` and passes
  after the fix.
- A new test opens a UTF-16 file from disk and saves it unedited through the app's own open
  and save path, once without a byte-order mark and once with one, in LE and BE. The bytes on
  disk are identical before and after. The BOM-less cases fail on `56e9ee4`.
- A new test has a plugin insert CRLF text into a CRLF document and saves it: every line
  ending in the saved bytes is CRLF, with no lone CR or LF. A second assertion checks that
  after `replaceSelection` with CRLF text the caret is at the selection start plus the
  length of the text as the buffer holds it.
- `bash Scripts/test.sh` ends with `** TEST SUCCEEDED **` and at least the 210 tests that
  pass on `56e9ee4`.

## Open questions
- How the encoding menu names a BOM-less UTF-16 file, and whether the user can choose that
  form for a file that has a mark. For the spec.
- Whether an older build can read a session file that names a new encoding value. For the
  spec.

ChatPRD reviewed this draft on 2026-12-30 (review 493d763a-97dd-4200-bdba-b74f957aea55, attempt 1):
- F1 edit: added a success signal that opens and saves UTF-16 files, with and without a mark, through the app's file path.
- F2 edit: added a success signal for the saved line endings after a plugin insert and for the caret after `replaceSelection`.
- F3 rejected: session restore and the encoding menu are unspecified — both are already listed under Open questions for the spec.
- F4 rejected: neither defect is reproduced yet — the draft says so, and each success signal requires its test to fail on `56e9ee4` first.
- F5 rejected: the exclusions of the referenced spec are not copied in — that spec is in this repo, and a copy here would be a second source to keep in step.
- F6 edit: Proposed outcome now says a mixed-line-ending file gets PR 28's question first.
- F7 question: whether a user can choose BOM-less UTF-16 for a file with a mark, and how the menu names the forms; already under Open questions.
- F8 question: whether an older build must read a session file written after this change; already under Open questions.
