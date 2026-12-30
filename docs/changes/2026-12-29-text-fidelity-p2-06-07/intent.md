---
change: 2026-12-29-text-fidelity-p2-06-07
status: draft
track: T2
author: james
accepted_by:
linear: APPS-90
source: conversation
build: not-started
chatprd:
chatprd_pushed_at:
chatprd_pushed_sha256:
chatprd_review:
chatprd_review_status: not-run:not-on-allowlist
chatprd_review_attempts: 0
risk: high
risk_reason: "It changes which bytes a save writes for UTF-16 files and for text a plugin inserted; if it breaks, a save can add or change bytes the user never touched."
touches:
  - NoteClarity/Models/TextModel.swift
  - NoteClarity/PluginSystem/PluginInstance.swift
  - NoteClarity/App/AppState.swift
  - NoteClarity/UI/StatusBarView.swift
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
   `FileEncoding.detect` reads such a file as `.utf16le` or `.utf16be`, and `encodeExact`
   puts a mark in front of both.

Both were read in the code on `main` at `56e9ee4`. Neither has been reproduced by a test yet.

## Proposed outcome
Text a plugin writes into the editor has the same line endings as text the user typed: the
buffer holds LF only, and a save writes the document's one line ending. The caret after
`replaceSelection` sits at the end of the inserted text.

A UTF-16 file opened without a byte-order mark is saved without one, and one opened with a
mark keeps it. Opening such a file and saving it unedited leaves its bytes identical.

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
promised. What a plugin reads back from the editor (`getText`, `getSelection`) is unchanged:
it already sees LF text. Files with mixed line endings keep the question PR 28 added.

## Success signals
- A new test opens BOM-less UTF-16 LE and BE bytes, encodes the decoded text again, and gets
  the same bytes. It fails on `56e9ee4` and passes after the fix.
- A new test calls `setText`, `replaceSelection` and `insertAt` from a plugin with CRLF and
  lone CR text and finds no carriage return in the buffer. It fails on `56e9ee4` and passes
  after the fix.
- `bash Scripts/test.sh` ends with `** TEST SUCCEEDED **` and at least the 210 tests that
  pass on `56e9ee4`.

## Open questions
- How the encoding menu names a BOM-less UTF-16 file, and whether the user can choose that
  form for a file that has a mark. For the spec.
- Whether an older build can read a session file that names a new encoding value. For the
  spec.
