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
2026-12-30):* "New encoding values", in memory. After Codex round 1 on PR 33 he approved
two changes ("Yes, both"): the session file keeps its older form (C2), and a save checks
that a file without a mark can still be recognised (C8).

**C2. An older build must still read the session file.** *Source:* intent Open questions;
ChatPRD F8; Codex round 1 on PR 33. The first draft of this spec accepted that an older
build could not read a session naming a new value, and said such a build sets the session
aside and keeps the drafts. That is what `main` does, not what the 2.0.0 (2) build in
`/Applications` does: its source (`5dbed4a`) returns silently from a session it cannot
decode and its next session save deletes drafts the new session does not name. *Resolution
(James, 2026-12-30, replacing the earlier one):* the session file keeps the five stored
values an older build knows, and records "no mark" in a separate key that older builds
ignore (R6, R8). No README warning is needed, because no session becomes unreadable.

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

**C7. E3 matches text and is a tripwire.** It reads the `** TEST SUCCEEDED **` line and
the `Executed N tests` count from the test log, so it depends on that output format, and a
count can hide a test that was renamed or removed while another was added.

**C8. Without a mark, nothing in the file says it is UTF-16.** *Source:* Codex round 1 on
PR 33. The app detects the encoding again on reload and on session restore, and the
detector needs enough zero bytes to recognise UTF-16. A BOM-less file edited down to text
with few of them (for example only CJK characters) would be read back as something else.
*Resolution (James, 2026-12-30):* check at the save. If the bytes about to be written
would not be detected as the document's own BOM-less encoding, the save writes the marked
form and says so (R9). Remembering the encoding across reload and restore was the option
not taken: every such path would have to carry it.

**C9. Find and Replace and typed input can still put a carriage return in the buffer.**
*Source:* Codex round 1 on PR 33 (`Search.swift`, `CodeTextView.swift`), read, not
reproduced. Both are older than this change and outside it. They are added to the findings
list as open.

**C10. The R9 message has nowhere to appear when the save happens after the last window
has closed.**
*Source:* Codex round 5 on PR 33, from reading the window lifecycle; not reproduced in a
running app. The message is drawn in the main window. Closing the last window quits the
app, and choosing Save in the question that follows writes the file after that window has
gone. A Quit chosen while a main window is still open is not this case. *Resolution (James, 2026-12-30):* narrow the promise instead of adding a notice
that works without a window. R9 promises the message only while a main window is open.
The bytes written are the same either way, and the status bar shows the marked encoding
when the file is next open.

**C11. Positions saved by an earlier build can point somewhere else after this change.**
*Source:* Codex rounds 5 and 6 on PR 33, which ran the normalizing and line-start code of
`8432bf3` and of this branch in memory; not reproduced in a running app. The session
stores a bookmark as a line number and the cursor as a UTF-16 offset, and restores both as
stored. The old code missed a line ending directly followed by a character the default
comparison joins to it: a combining mark, and by Codex's tests also U+200C (zero-width
non-joiner) and U+1F3FF (a skin-tone modifier); the list is not known to be complete. In a
file with such line endings, measured cases are:
- a clean LF or CR file: a bookmark below such an ending lands one line early;
- a clean CRLF file: the old buffer kept that CRLF as two units, so a cursor after it
  lands one unit late (the restore clamps it to the end of the text);
- an unsaved draft of a CRLF file written by the old build: the draft holds two LFs for
  that ending, both now counted, so a bookmark below it lands one line early and the
  cursor is right.
The shift adds up, one for each such ending before the position, and the next session
save stores the position where it landed. *Resolution (James, 2026-12-30):* a known
limit, recorded here and in the findings list (P2-23). No translation of old positions:
it would have to keep the old miscounting code to translate from it.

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
  and BE. A file with mixed line endings still gets PR 28's question first, and R9 is the
  other exception. (intent: Proposed outcome, second paragraph)
- **R5.** The status bar's encoding menu lists "UTF-16 LE BOM", "UTF-16 BE BOM", "UTF-16 LE
  (no BOM)" and "UTF-16 BE (no BOM)", ticks the one the active document has, and lets the
  user choose any of them; the choice decides whether the next save writes a mark. The
  Settings "Default encoding" picker lists only the five encodings it lists today, with the
  two marked UTF-16 ones under their new names. (C3, C6)
- **R6.** A session or a default-encoding setting written by the current build reads the
  same in the new build: the five existing stored values and their meanings do not change.
  A session written by the new build uses only those five values for `encoding`, so the
  2.0.0 (2) build's session reader decodes it. (intent: Constraints; C2)
- **R7.** `Plugins/noteclarity.d.ts` and `BundledPlugins/noteclarity.d.ts` do not change.
  (intent: Constraints)
- **R8.** A tab whose document has a BOM-less encoding gets `noBOM: true` in its session
  entry, and restoring that entry in the new build gives the BOM-less encoding back,
  for a clean tab and for an unsaved draft. (C2)
- **R9.** When a BOM-less UTF-16 document is saved and the bytes about to be written would
  not be detected as that same encoding, the save writes the marked form of that byte
  order instead, the document's encoding becomes the marked one after the write succeeds,
  and a message in the main window then says so. "Not detected as that same encoding"
  includes bytes read as the other byte order, and an emptied document, which is written
  as the mark alone. A save made after the last main window has closed, which is the
  save offered while the app quits, writes the same bytes and shows no message. (C8, C10)

## Design
**Line endings (R1 to R3).** In `PluginInstance.swift`, the three write calls pass the
plugin's text through `LineEnding.normalizeToLF` before it reaches the editor, as
`CodeTextView.paste` already does for pasted text. `replaceSelection` computes the caret
from the normalized text. `EditorController` does not change. This covers the three
plugin writes only; Find and Replace and typed input are C9.

**Byte-order mark (R4 to R6).** `FileEncoding` gains two cases with the stored values
`utf16leNoBOM` and `utf16beNoBOM`. The display names of all four UTF-16 cases are the ones
in R5. `FileEncoding.decode` returns them
from the branch that recognises UTF-16 without a mark; the branches that read a mark keep
returning `.utf16le` and `.utf16be`. `encodeExact` writes the two new cases with no mark.
Everything that already carries a document's encoding (the document, the session entry,
the reload comparison, `setEncoding`) carries the new values in memory with no further
change. A `switch` with no `default` cannot leave them out; `encodeLossy` has a `default`
and sends them to `encodeExact`, which is right for them. A file whose mark is added or
removed by another program reads as a changed encoding on reload, as a change between
UTF-8 and UTF-8 BOM does today.

**Session file (R6, R8).** `SessionDoc` gains an optional `noBOM`. Writing an entry stores
the marked value of the same byte order in `encoding` and `noBOM: true`; reading combines
them. `FileEncoding` provides both directions, so the session code holds no table.

**Save check (R9).** In `AppState.write`, after the text is encoded and before the write:
for a BOM-less encoding, if `FileEncoding.decode` of those bytes does not return the same
encoding, the text is encoded again in the marked form. Once `FileSaver.write` succeeds the
document's encoding is set to the marked form and the message is shown; a failed write
changes neither. The message is a toast, which only the main window draws, so a save
made once that window has closed adds it to a list nothing displays (C10). `decode` samples 1024 bytes for its zero-byte test and then converts and
re-encodes the whole data, possibly for both byte orders, so the check's cost is linear in
the file's size.

**Line-ending replacement.** `LineEnding.normalizeToLF` compares literally: the default
comparison treats a line ending followed by a combining mark as one unit, so it could leave
a CR in place or double a newline (Codex round 2 on PR 33). `serialize` walks the text one
scalar at a time for the same reason. For CRLF and CR output a bare LF becomes one
terminator, and so does a CRLF already in the buffer; a lone CR is copied. Before this
change a CRLF in the buffer was written with a doubled CR unless a combining mark followed
it, and an LF before a combining mark was not converted at all. LF output is unchanged.

**Line counting.** The three places that count lines by searching for LF (the editor's line
starts and its count of new lines in an edit, in `EditorController.swift`, and the symbol
list's line starts in `LanguageRules.swift`) search literally too. They had the same
weakness, and once a CRLF before a combining mark became one LF they missed it, which
moved line numbers, symbols and bookmarks by one (Codex round 4 on PR 33). Positions that
an earlier build saved under the old count are restored as stored (C11). Other searches
for a line ending in the app (first-line language detection, and the paste and typed-input
checks in `CodeTextView.swift`) are not changed here; the last two are P2-22.

`FileEncoding` gets a list of the encodings offered for new files, which is the five
existing cases. `SettingsView` uses that list; `StatusBarView` keeps using all cases.

## Security and data
No new permission, network call, file path or stored secret. The stored-value change is
additive: one new optional key, `noBOM`, can appear in a `session.json` entry. Older builds
ignore it (C2). Nothing is logged that was not logged before.

## Acceptance checks
- **A1 (R1).** A test calls each of the three plugin writes with CRLF text and with lone
  CR text and asserts the buffer has no carriage return and the expected LF text. Fails on
  `8432bf3`.
- **A2 (R2).** A test selects a range, calls `replaceSelection` with CRLF text of a different
  length that includes a character outside the basic plane, and asserts the caret offset. Fails on `8432bf3`.
- **A3 (R3).** A test has a plugin insert CRLF text into a CRLF document, saves through the
  app's save path, and asserts every line ending in the saved bytes is CRLF. Fails on
  `8432bf3`.
- **A4 (R4).** A test writes UTF-16 files to disk (LE and BE, with and without a mark),
  opens and saves each unedited through the app's open and save path, and compares the
  bytes; it then edits and saves each, to show the write ran. The two cases without a mark fail on `8432bf3`; the two with a mark pass there and
  are the control.
- **A5 (R5, R6).** A test asserts the list for new files equals the five existing cases,
  that the four UTF-16 cases have the names in R5, and that a settings value holding each
  of the five existing stored values decodes to the same case as before.
- **A9 (R6).** A test opens one unsaved draft for each of the five existing stored values,
  restores the session, and asserts every tab comes back with its encoding. Passes on
  `8432bf3` and after the fix; it is a control against changing a stored value.
- **A10 (R4).** A test opens a BOM-less UTF-16 file, in LE and in BE, and asserts that a
  reload after an outside edit shows the new text with the encoding kept, that the
  encoding survives a session save and restore, and that Save As writes no mark. Fails on
  `8432bf3`.
- **A14 (R6, R8).** A test saves a session with an unsaved BOM-less draft and asserts the
  entry's `encoding` is one of the five existing values, that `noBOM` is true, that a copy
  of the 2.0.0 (2) build's session types decodes the file, and that restoring gives the
  BOM-less encoding back. Fails on `8432bf3`.
- **A15 (R9).** A test opens a BOM-less file of four Latin and two CJK characters, in LE
  and in BE, deletes the Latin ones and saves. The file has a mark, the document's encoding
  is the marked one, and a reload through the app, after the buffer and encoding are thrown
  away in memory, shows the same text. Passes on `8432bf3`, where every UTF-16 save wrote a
  mark; it is the control that the fix did not lose that protection. The rest of R9 is in
  A11.
- **A11 (R5, R9).** A test opens a UTF-16 file with a mark, chooses the BOM-less form, saves,
  and asserts the bytes have no mark; then the reverse. Fails on `8432bf3`.
  The same test then covers R9: text that would not be read back as the
  chosen BOM-less form keeps the mark, the document becomes the marked encoding and one new
  message says so; a write that fails changes neither the encoding nor the messages; and a
  document emptied while still BOM-less is written as the mark alone, read back as the
  marked encoding by a reload and a session restore, with text typed afterwards saved as
  UTF-16.
- **A12 (R4).** A test decodes BOM-less UTF-16 LE and BE bytes with `FileEncoding.decode`
  and encodes the text again with the encoding it returned; the bytes are equal. Fails on
  `8432bf3`. (intent: Success signals, first line)
- **A6 (all).** `bash Scripts/test.sh` ends with `** TEST SUCCEEDED **` and runs at least
  224 tests: the 210 on `8432bf3` plus the fourteen this change adds (tripwire, C7).
- **A7 (R7).** `bash Scripts/check-plugins.sh` exits 0 and `git diff` against the merge
  base shows no change to either `noteclarity.d.ts`.
- **A8 (R5).** A screenshot of the status bar menu with a BOM-less UTF-16 LE file open
  shows the four names in R5 and the tick on "UTF-16 LE (no BOM)".
- **A13 (R9).** The README says a file without a mark gains one when it could not
  otherwise be recognised, with a message when a main window is open and none for a save
  made after the last window has closed; read in review.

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
