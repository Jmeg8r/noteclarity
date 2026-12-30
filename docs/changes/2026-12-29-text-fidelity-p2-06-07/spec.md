---
change: 2026-12-29-text-fidelity-p2-06-07
status: accepted
track: T2
intent: ./intent.md
accepted_by: james
linear: APPS-90
skills_in_force: []
claude_config_sha: c9f2402
chatprd: b136364b-4b76-4c53-b356-2c31cc394c60
chatprd_pushed_at: 2026-12-30T05:22:30.627Z
chatprd_pushed_sha256: 51b2f9fbec3fa2264087ef1a8b2d0a1e2edec1127cc9c467dbb4d114b2005a15
chatprd_review: 346e63cb-837e-42e9-806f-7c9b69f83256
chatprd_review_status: ok
chatprd_review_attempts: 1
---
# Spec: fix P2-06 and P2-07

## Flagged concerns

**C1. How the app remembers that a UTF-16 file has no byte-order mark.** *Source:* the
intent's Proposed outcome; two readings. New encoding values travel wherever `encoding`
already goes (reload, session, Save As), so no path can forget them. A separate flag keeps an
older build able to read the session, but every path that copies or rebuilds a document must
carry it, which is how P2-08 happened with the mixed-endings flag. *Resolution (James,
2026-12-30):* "New encoding values". The cost he accepted is in C2.

**C2. An older build cannot read a session that names a new encoding value.** *Source:*
intent Open questions; ChatPRD F8. `restoreSession` decodes the whole session at once
(`AppState.swift`, `restoreSession`); a value it does not know fails the decode, and the
build moves the session file aside as `corrupt-<id>`, shows a message and keeps the drafts.
The tabs are not restored. This applies to the 2.0.0 (2) build in `/Applications` if it is
started after a newer build saved a session with a BOM-less UTF-16 tab open. *Resolution
(James, 2026-12-30):* accepted with C1, with a "README note" that says so (R8). Sessions
written by the current build still restore in the new one (R6).

**C3. Whether the user can choose the BOM-less forms.** *Source:* intent Open questions;
ChatPRD F7. *Resolution (James, 2026-12-30):* "Status bar only". The status bar's encoding
menu lists them; the Settings picker for new files does not.

**C4. Policy not applied: `design:ux-copy`.** *Source:* `/spec` step 2; two new menu labels
are user-facing. *Recommended:* accept without it. The labels follow the pattern the menu
already uses ("UTF-8", "UTF-8 BOM") and `DESIGN.md` sets no wording rule for them.
*Resolution (James, 2026-12-30):* "Waive both". The labels are the ones he chose in C6.

**C5. Policy not applied: `security-review`.** *Source:* `/spec` step 2; the change touches
the plugin boundary. *Recommended:* accept without it. The change removes carriage returns
from text a plugin already has permission to write, and adds no permission, call or data
path. The Codex review of the PR still runs. *Resolution (James, 2026-12-30):* "Waive
both".

**C6. The existing labels "UTF-16 LE" and "UTF-16 BE" write a mark without saying so.**
The draft recommended leaving them; ChatPRD disagreed (F6, F8, F9). *Resolution (James,
2026-12-30):* "Rename marked ones". The four entries read "UTF-16 LE BOM", "UTF-16 BE BOM",
"UTF-16 LE (no BOM)" and "UTF-16 BE (no BOM)". Only the displayed text changes; the stored
values `utf16le` and `utf16be` keep their meaning.

**C7. A6 matches text and is a tripwire.** It reads the `** TEST SUCCEEDED **` line and
the `Executed N tests` count from the test log, so it depends on that output format, and a
count can hide a test that was renamed or removed while another was added.

## Requirements
- **R1.** After a plugin calls `setText`, `replaceSelection` or `insertAt` with text that
  contains CRLF or lone CR, the editor buffer contains no carriage return: each CRLF and
  each lone CR has become one LF. (intent: Proposed outcome, first paragraph)
- **R2.** After `replaceSelection`, the caret is at the selection's start plus the length
  of the inserted text as the buffer holds it. (intent: Proposed outcome)
- **R3.** A save after such a call writes only the document's line ending. (intent:
  Proposed outcome; Success signals)
- **R4.** A UTF-16 file opened without a byte-order mark is saved without one; one opened
  with a mark keeps it. Opened and saved unedited, the bytes on disk are identical, in LE
  and BE. A file with mixed line endings still gets PR 28's question first. (intent:
  Proposed outcome, second paragraph)
- **R5.** The status bar's encoding menu lists "UTF-16 LE BOM", "UTF-16 BE BOM", "UTF-16 LE
  (no BOM)" and "UTF-16 BE (no BOM)", ticks the one the active document has, and lets the
  user choose any of them; the choice decides whether the next save writes a mark. The
  Settings "Default encoding" picker lists only the five encodings it lists today, with the
  two marked UTF-16 ones under their new names. (C3, C6)
- **R6.** A session or a default-encoding setting written by the current build reads the
  same in the new build: the five existing stored values and their meanings do not change.
  (intent: Constraints)
- **R7.** `Plugins/noteclarity.d.ts` and `BundledPlugins/noteclarity.d.ts` do not change.
  (intent: Constraints)
- **R8.** The README says that a session saved with a BOM-less UTF-16 tab open cannot be
  read by builds before this change, and that such a build sets the session aside and keeps
  the drafts. (C2)

## Design
**Line endings (R1 to R3).** In `PluginInstance.swift`, the three write calls pass the
plugin's text through `LineEnding.normalizeToLF` before it reaches the editor, as
`CodeTextView.paste` already does for pasted text. `replaceSelection` computes the caret
from the normalized text. `EditorController` does not change: its other callers (find and
replace, reload) pass text the app already holds in LF form.

**Byte-order mark (R4 to R6).** `FileEncoding` gains two cases with the stored values
`utf16leNoBOM` and `utf16beNoBOM`. The display names of all four UTF-16 cases are the ones
in R5. `FileEncoding.decode` returns them
from the branch that recognises UTF-16 without a mark; the branches that read a mark keep
returning `.utf16le` and `.utf16be`. `encodeExact` writes the two new cases with no mark.
Everything that already carries a document's encoding (the document, the session entry,
the reload comparison, `setEncoding`) carries the new values with no further change, and
the compiler rejects any `switch` that leaves them out. A file whose mark is added or
removed by another program reads as a changed encoding on reload, as a change between
UTF-8 and UTF-8 BOM does today.

`FileEncoding` gets a list of the encodings offered for new files, which is the five
existing cases. `SettingsView` uses that list; `StatusBarView` keeps using all cases.

## Security and data
No new permission, network call, file path or stored secret. The stored-value change is
additive: two new strings can appear in `session.json`. What an older build does with them
is C2. Nothing is logged that was not logged before.

## Acceptance checks
- **A1 (R1).** A test calls each of the three plugin writes with CRLF text and with lone
  CR text and asserts the buffer has no carriage return and the expected LF text. Fails on
  `56e9ee4`.
- **A2 (R2).** A test selects a range, calls `replaceSelection` with CRLF text, and asserts
  the caret offset. Fails on `56e9ee4`.
- **A3 (R3).** A test has a plugin insert CRLF text into a CRLF document, saves through the
  app's save path, and asserts every line ending in the saved bytes is CRLF. Fails on
  `56e9ee4`.
- **A4 (R4).** A test writes UTF-16 files to disk (LE and BE, with and without a mark),
  opens and saves each unedited through the app's open and save path, and compares the
  bytes. The two cases without a mark fail on `56e9ee4`; the two with a mark pass there and
  are the control.
- **A5 (R5, R6).** A test asserts the list for new files equals the five existing cases,
  that the four UTF-16 cases have the names in R5, and that a settings value holding each
  of the five existing stored values decodes to the same case as before.
- **A9 (R6).** A test restores a session file written in the current format, with one tab
  for each of the five existing stored values, and asserts every tab comes back with its
  encoding. Passes on `56e9ee4` and after the fix; it is a control against changing a
  stored value.
- **A10 (R4, C1).** A test opens a BOM-less UTF-16 file and asserts the encoding survives
  a session save and restore, a reload after an outside edit that keeps the file BOM-less,
  and Save As to a new name, whose bytes have no mark. Fails on `56e9ee4`.
- **A11 (R5).** A test opens a UTF-16 file with a mark, chooses the BOM-less form, saves,
  and asserts the bytes have no mark; then the reverse. Fails on `56e9ee4`.
- **A12 (R4).** A test decodes BOM-less UTF-16 LE and BE bytes with `FileEncoding.decode`
  and encodes the text again with the encoding it returned; the bytes are equal. Fails on
  `56e9ee4`. (intent: Success signals, first line)
- **A13 (R8).** The README sentence in R8 is present; read in review.
- **A6 (all).** `bash Scripts/test.sh` ends with `** TEST SUCCEEDED **` and runs at least
  210 tests (tripwire, C7).
- **A7 (R7).** `bash Scripts/check-plugins.sh` exits 0 and `git diff` against the merge
  base shows no change to either `noteclarity.d.ts`.
- **A8 (R5).** A screenshot of the status bar menu with a BOM-less UTF-16 LE file open
  shows the four names in R5 and the tick on "UTF-16 LE (no BOM)".

## Open questions
None. The intent's two open questions are answered by C2 and C3 (James, 2026-12-30).

ChatPRD reviewed this draft on 2026-12-30 (review 346e63cb-837e-42e9-806f-7c9b69f83256, attempt 1):
- F1 edit: added A10, which checks the new values survive session restore, reload and Save As.
- F2 edit: James chose a README note for the downgrade case; added R8 and A13.
- F3 edit: added A11, which checks that choosing a form changes the bytes the save writes.
- F4 edit: James waived `design:ux-copy` in words; recorded in C4.
- F5 edit: James waived `security-review` in words; recorded in C5.
- F6 edit: James chose to rename the marked entries; C6 and R5 rewritten.
- F7 rejected: A6 should compare test names with the baseline — C7 already names that limit of the count, and A1 to A5 and A9 to A12 are named tests checked one by one.
- F8 edit: "UTF-16 LE" becomes "UTF-16 LE BOM" (R5).
- F9 edit: "UTF-16 BE" becomes "UTF-16 BE BOM" (R5).
- F10 edit: added A12, the codec-level decode and re-encode test the intent names.
- F11 edit: added A9, a full restore of a session in the current format.
- F12 question: answered by James on 2026-12-30, both waived (C4, C5).
