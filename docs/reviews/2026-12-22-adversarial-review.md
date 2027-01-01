# NoteClarity adversarial review, 2026-12-22

**Reviewed commit:** forge `main` at `9c09dc0`. Line numbers below refer to that commit.

**Method:** the app is 6,189 lines of Swift on `main`. I read the plugin system, the
document, session and file code, the editor and search line by line on the July checkout
(`a3e73f2`), then every source change between it and `main` and the three new files. I
skimmed the SwiftUI views (main window and settings through summaries; tab bar and status
bar not at all) and read only part of the syntax rules. I then tried to break each suspected
weakness with a probe. A finding is listed as confirmed only if a probe reproduced it; the
rest are marked "read only" or say what was not tested. Probes are in
`docs/reviews/2026-12-22-probes/`; `ProbeTests.swift` goes in `NoteClarityTests/` to run, and
its `setCursor` case is the one `main` has already fixed.

**Baseline:** the project's 74 tests pass on `9c09dc0` (run in an isolated copy with its own
bundle id, the way `Scripts/test.sh` does). The build gives 14 `ImplicitStrongCapture`
warnings and no errors.

Severity follows the Ironclad "grade by harm" definitions.

## State of the project

- The plugin boundary, file decoding and session recovery have had real hardening since the
  July review. Seven problems I found in an older checkout were already fixed on `main`
  (listed at the end).
- **On 2026-12-22 the working checkout was 34 commits behind `origin/main`** (at `a3e73f2`,
  July). A pull would refuse there: 9 files untracked in it are tracked on `main`
  (`lefthook.yml`, `.gitleaks.toml`, `.coderabbit.yaml`, five `Scripts/` files and others). Its
  `CLAUDE.md` was the old one too, so a session started there got stale project rules.
- **On 2026-12-22 the installed app was a July build.** Its binary has no
  `nc.plugin.grants.v2` string, so it has neither identity-bound grants nor the later crash
  and data-loss fixes.
- Carried over from the July review and still open: no `@MainActor` anywhere (main-thread
  ownership is by convention), and `AppState.swift` is 1,029 lines.

## P1

**Both fixed on `main` by PR 27 (merge `2a6b070`).** While fixing them I found that WebTransport
leaked the same way as WebRTC, from web workers too, and that the script-based fix suggested
under P1-01 would have left it open. The fix uses WebKit's Lockdown Mode instead. DNS prefetch
could not be measured and is not known to be closed.

### P1-01 A panel without the `network` permission can still send data out over WebRTC
`PanelController.swift:135-136` blocks only `^https?://` and `^wss?://`. WebRTC traffic is
not a URL load, so the rule list never sees it. `RTCPeerConnection` exists in the panel web
view.

- **Evidence:** `webview.swift` loads a page with the app's exact rule list and web view
  settings. The page's `fetch` to `https://example.invalid/x` fails; that host never resolves,
  so the failure alone does not show that the rule blocked it. A UDP listener on loopback
  then receives STUN packets from the page (20 bytes, magic cookie `21 12 a4 42`). A
  control packet proved the listener worked first.
- **Not tested:** a remote host. I only pointed it at loopback.
- **Why it matters:** both bundled panel plugins hold exactly `editor.read` + `ui.panel`.
  A plugin with that pair can read the document and leak it. This breaks the project
  standard that the panel web view stays locked down, and the comment in
  `PanelController.swift` at `9c09dc0` (lines 20-21) that `ui.panel` alone can never reach
  the network. The README's panel paragraph there (lines 204-207) promises only that
  http(s) and WebSocket loads are blocked.
- **Fix direction:** remove `RTCPeerConnection`, `webkitRTCPeerConnection` and
  `RTCDataChannel` with a document-start user script in all frames, and add a regression
  test built from the probe. A content rule list cannot do this.

### P1-02 Panel script can open any https URL in the default browser with no user action
`PanelController.swift:185-188` treats `.linkActivated` as a user click and calls
`NSWorkspace.shared.open(url)`. A scripted `element.click()` arrives with the same type.

- **Evidence:** `webview.swift` calls `a.click()` from a timer. The delegate receives
  `linkActivated` for `https://example.invalid/collect?doc=SECRET-DOCUMENT-TEXT`. The probe
  prints the URL the app would open and does not open it.
- **Why it matters:** the URL can carry document text, so this is a second way out for a
  plugin without `network`, and it can open pages of the plugin's choosing.
- **Fix direction:** ask before opening ("<plugin> wants to open <full URL>"), or allow only
  hosts the manifest declares.

## P2

**P2-01 to P2-03 are fixed on `main` by PR 28 (merge `c6e2dc1`), and P2-04 and P2-05 by PR 29
(merge `6e835ef`).**
Both were merged without a Codex PASS, by James's decision on 2026-12-23. The code had eight
review rounds (five on PR 28 before the plugin work was split out, then three on each PR) and
the last still ended with open P2s, listed under "Open after PR 28 and PR 29" below. Those are
narrower than the five findings here. Each change's `spec.md` has a section "What is promised,
and what is not" that says which interference from other programs is out of scope.

### P2-01 Saving through a symlink replaces the link and leaves the real file unchanged
`AppState.swift:213` opens with `standardizedFileURL`, which does not resolve symlinks, and
`AppState.swift:421` saves with `Data.write(options: .atomic)`.

- **Evidence:** `atomic.swift`. After an atomic write to `link.txt -> real.txt`, `link.txt`
  is a regular file with the new text and `real.txt` still has the old text. The same write
  breaks a hard link (the other name keeps the old content) and drops extended attributes
  such as Finder tags. Permissions survive.
- **Not tested:** driving the save through the app's UI. The probe shows Foundation's
  behaviour and the two lines above are the app's code path.
- **Why it matters:** editing a symlinked dotfile silently detaches it from its target.
  This contradicts the standard that saving never loses bytes silently.
- **Fix direction, as first suggested:** resolve symlinks before writing and use
  `FileManager.replaceItemAt`. That call was tried and rejected: a probe showed it changes
  permissions from 640 to 600. PR 28 copies the metadata itself and rewrites in place when it
  cannot (`docs/changes/2026-12-23-p2-data-integrity/plan.md`, "Options not taken").

### P2-02 A file with mixed line endings is rewritten to one style on save, with no notice
`TextModel.swift:190` picks the majority ending and `TextModel.swift:215` applies it to
every line.

- **Evidence:** `decode-main.swift` case 2. `a\r\nb\r\nc\nd\n` saves back as all CRLF with
  no edits made.
- **Why it matters:** every save of such a file changes bytes the user did not touch, which
  shows up as whole-file diffs in git.
- **Fix direction:** detect mixed endings at open and say so (status bar plus a one-time
  notice), or keep per-line endings.

### P2-03 Replace with "in selection" on edits text outside the selection
`Search.swift:126` (`replaceCurrent`) never adjusts `findState.scopeRange`; only Replace All
does (line 156). Ordinary typing does not adjust it either.

- **Evidence:** `ProbeTests.testProbe_replaceCurrentLeavesSelectionScope`. Text `aaaa aaaa`,
  first word selected, find `a`, replace with nothing, Replace pressed 8 times. Expected
  ` aaaa`; actual is a single space. Every `a` in the second word was deleted.
- **Fix direction:** shift the scope by each replacement's length change, and on any edit
  inside or before it.

### P2-04 Plugin IDs that differ only by letter case share one storage file
`PluginInstance.swift:39` names the file `<id>.json`. The duplicate-ID check
(`PluginManager.swift:204`) is case-sensitive, and the default macOS volume is not.

- **Evidence:** `ProbeTests.testProbe_caseVariantIDsShareStorage`. Plugin `Probe.Case`
  read the value plugin `probe.case` stored.
- **Why it matters:** a plugin with only `storage` can read and overwrite another plugin's
  saved data by choosing its ID.
- **Fix direction:** compare IDs case-insensitively in the duplicate check, or reject
  uppercase in `isValidID`.

### P2-05 Bundled plugins come back when deleted, and fixes to them never reach an existing install
`PluginManager.swift:119` seeds only when the destination folder is missing, and line 135
then enables it and stores a grant.

- **Read only**, not exercised.
- **Effect 1:** deleting a bundled plugin's folder brings it back at the next launch,
  enabled and granted. There is no way to remove one for good.
- **Effect 2:** once a folder exists, a newer app version never updates it. A security fix
  to a bundled plugin (the Markdown preview's URL allowlist, for example) stays out of every
  existing install.
- **Fix direction:** record "removed by user" per bundled ID, and re-seed when the bundled
  digest differs from the one first seeded and the installed copy is unmodified.

## P3

- **P3-01 Grant identity covers only `plugin.json` and the entry script the manifest names**
  (`PluginPolicy.swift:52`; usually `main.js`). `panel.html` and anything else a plugin loads
  with `readResource` can change without a new prompt. This matches the written standard, so it is a design limit to record.
- **P3-02 The permission prompt lists raw ids** such as `fs.write`
  (`PluginManager.swift:324-338`), with no plain-language meaning. `fs.read` and `fs.write`
  reach every file the user can, since the app is unsandboxed (README says so). The
  Settings row (`SettingsView.swift:184`) shows the requested permissions as if they were
  in effect when nothing is granted.
- **P3-03 `ui.showDialog` takes any title** (`PluginInstance.swift:439`) and the alert does
  not name the plugin, so a plugin can imitate an app or system prompt.
- **P3-04 (fixed by PR 28)** A save now compares the file's stamp and contents with what the
  document last read before it writes, so an unseen outside change is not written over. It
  is asked about when the document has unsaved edits; a clean document can reload it without
  asking, and unchanged bytes of the same file are accepted silently. As found: Save does not compare the
  file's modification date with the last known one (`AppState.swift:393-430`), and `pauseForOwnWrite` cancels a pending change notice
  (`FileWatcher.swift:57`). An outside change within about 300 ms of a save, or on a volume
  where the watcher gets no events, is overwritten without a prompt. Read only. The watcher
  still cancels the pending notice; what remains open in saving is
  P2-18 to P2-20 and P2-28.
- **P3-05 A file of NUL bytes opens as UTF-16 text with no binary warning**, and UTF-8
  without a byte-order mark that is cut off or has one bad byte opens as Latin-1 with no
  notice (`TextModel.swift:84`, `:99`). With a byte-order mark, bad UTF-8 shows a recovery
  notice. The Latin-1 case still round-trips its bytes; the NUL file gains a byte-order mark
  on save (see P2-07). `decode-main.swift` cases 3 and 4.
- **P3-06 Find Next moves keyboard focus to the editor** (`EditorController.swift:143`).
  A second Return in the Find field would then type a newline over the selected match.
  Read only; I did not drive the UI.
- **P3-07 Find All reports a count the text view did not select.** `NSTextView` merges
  adjacent ranges and drops all but one empty range. Cosmetic.
- **P3-08 Test seams are compiled into release builds** (`AppProfile.swift:7-8`).
  `NOTECLARITY_TEST_MODE=1` turns off the loading of plugins and the update check at launch
  (the menu commands for both still work), and without
  `NOTECLARITY_SUPPORT_DIR` it stops the app on a precondition.
- **P3-09 External reload reads up to 50 MB on the main thread**, and a failed reload marks
  a clean document as changed (`AppState.swift:476-482`).

- **P3-10 A visible panel that registers again under the same ID may go blank**
  (`MainWindowView.swift:36-37`, `:102-103`; `SidebarView.swift:34`). The old web view is torn
  down, and the empty `updateNSView` cannot install the new one. Reported by Codex on PR 27;
  not reproduced.

## Added on 2026-12-23, reported by Codex on PR 28

Older than PR 28 and outside it. Read by Codex, not reproduced. Line numbers are from PR 28
while it was in review (commits `009457c` to `37cae44`) and have moved since.

- **P2-06 (fixed by PR 33) Plugins can put carriage returns into the editor.** The three plugin
  writes now convert their text to LF first. As found: text from a plugin is inserted
  without converting its line endings (`PluginInstance.swift:259-264`, `:276-284`, `:304-315`), so
  an LF file can be saved with stray CR characters.
- **P2-07 (fixed by PR 33) A UTF-16 file without a byte-order mark gains one on save**, even
  with no edits. Such a file now has its own encoding value and is saved without a mark,
  unless its bytes would then not be read back as the same encoding; then the mark is kept
  and a message in the main window says so while one is open (P2-24). As found:
  (`TextModel.swift:77-93`, `:135-140`). Codex gave this no severity; P2 is my grading.
- **P3-11 "Saved with unrepresentable characters replaced" appears before the write**
  (`AppState.swift:520-522`), so a failed save can show both messages. Severity also mine.
- **P3-12 A plugin's script is read again after its digest is checked**
  (`PluginManager.swift:262-284`, `PluginInstance.swift:80-85`), so a script saved between the
  two reads runs without matching the digest. Reported in round 5; severity mine.
- **P3-13 is now P2-30 (fixed by PR 45).** A plugin that edits the document on `document.saved` could
  lose that edit at close.
- **P3-14 Replace All reports success even if the text view refuses the change**
  (`Search.swift:174-178`, `EditorController.swift:131-139`). Codex found no ordinary way to
  trigger the refusal. Reported in round 5; severity mine.

## Open after PR 28 and PR 29

The P2s of the last Codex round on each PR (round 8, 2026-12-23), open at the merge. Read by
Codex, not reproduced. The verbatim reviews are comments on the two PRs.

Saving (PR 28, `docs/changes/2026-12-23-p2-data-integrity`):

- **P2-08 (fixed by PR 30) A failed Save As can switch off the mixed-endings question.** Reviewing the document's
  own moved file sets the mixed flag from that file; when the save then fails, the binding is
  put back but the flag is not, so a later Save can convert without asking
  (`AppState.swift`, `saveAs`).
- **P2-09 (fixed by PR 30) Opening a moved file can show a tab that still saves to the old name.** When the move
  collides with another open tab, or the file is over the open limit, the tab is shown without
  following the file, and saving recreates the old name (`AppState.swift`, `activate(_:openedAs:)`).
- **P2-10 (fixed by PR 36) A file renamed away during the close or quit question is recreated.**
  Save now stops unless the tab was already marked as missing its file before the first
  question, with a message while a main window is open. As found: Choosing Save
  writes a new file at the old name; the renamed file keeps the old contents.
- **P2-11 (fixed by PR 38) Restoring a session re-reads an unedited document by its name.** The
  tab now comes back with its own file when that is found and can be read, and otherwise only
  with a file saved anew at exactly the same path; sessions that did not record the file and its version still reopen by name,
  and a tab with unsaved edits still takes the place of one without for the same file (APPS-104,
  `docs/changes/2026-12-30-reopen-own-file`). As found: If the name is a link
  that was redirected, the tab silently becomes the other file (`AppState.swift`, session restore).
- **P2-12 (answered in the spec by PR 36) A tag or access-list change made while a save question
  is open is not noticed.** A test shows the change is kept by the save, so nothing is lost; the
  spec now says so. As found: The
  spec says such a file is not written over; the check starts only when the write begins.

Plugins (PR 29, `docs/changes/2026-12-23-p2-plugin-install`):

- **P2-13 (fixed by PR 40) A Plugins folder that cannot be searched leaves an empty failure note**, so a bundled
  plugin deleted afterwards can return enabled (`BundledPluginSeeder.swift`, lock failure).
- **P2-14 (fixed by PR 40) A plugin folder that cannot be searched loses its remembered ID**, so a case variant
  can load and reach its stored data (`PluginManager.swift`, `scan`).
- **P2-15 (fixed by PR 40) A manifest that is valid JSON with a number too large to read reserves no ID**
  when its folder has no remembered ID; a folder that has one falls back to it
  (`PluginManager.swift`, `readID`).
- **P2-16 (fixed by PR 40) Reinstalling a bundled plugin moves an edited copy's approval to the bundled code**
  when the permissions are the same (`PluginManager.swift`, `applySeedChanges`).
- **P2-17 (fixed by PR 40) The README's way to get the original plugins back can lose an edited copy** if a
  failure note is still standing without the "could not record" message having been shown.
- **P2-29 (APPS-108) A folder that is no longer a plugin can still count as a second copy** when a bundled
  plugin is first installed, because the ID it had is still remembered at that moment. The plugin
  is then installed but not switched on. Found by Codex on PR 40, unchanged by it
  (`PluginManager.swift`, `isClaimedElsewhere`).

## Open after PR 30

PR 30 (merge `401e400`, `docs/changes/2026-12-23-save-as-and-moved-open`) fixed P2-08 and
P2-09. A tab whose file was moved onto a name another open tab holds is now refused with a
message when that name is opened, instead of being shown. It was merged without a Codex PASS,
by James's decision on 2026-12-23, after five review rounds that all ended in FAIL. The
verbatim reviews are comments on the PR. Three P2s were open at the merge. Read by Codex; the
first two were also reproduced by tests (added in `e42e1c1`, removed in `d333a28` together
with the fix that was tried for them). Each needs the app to handle something while one of
its own questions is on screen.

- **P2-18 A recheck during a Save As question can give a second tab the file the saving tab
  read.** After a cancel both tabs record that file. The second tab's save is refused, and
  opening the name shows the second tab if it was opened first, and otherwise refuses with a
  message (`AppState.swift`, `saveAs` and `recheckAllDocumentsForExternalChanges`).
- **P2-19 A file opened while a Save As question is open gets its own tab, and the Save As
  then writes to it.** Both tabs are then bound to one path (`AppState.swift`, `saveAs` and
  `finishOpen`). Also on `main` before PR 30.
- **P2-20 The timed session backup can record a Save As's provisional binding.** If it runs
  while the mixed-endings question is open and the save is then cancelled, the backup keeps
  the cancelled destination until the next session save (`AppState.swift`, `saveSession`).

## Added on 2026-12-30, reported by Codex on PR 33

Older than PR 33 and outside it. Read by Codex; reproduced by the tests of PR 34.

- **P2-21 (answered at the save by PR 34) Find and Replace can put carriage returns into
  the editor.** It still can: a literal replacement is inserted as typed, and a regex
  template as expanded (`Search.swift`, replace and replace all). What PR 34 changes is
  the file: a save converts the whole text, so only the document's line ending is written
  (only when the converted file would read back as the same text; otherwise the buffer
  is written as it is, as before).
- **P2-22 (answered at the save by PR 34) Text inserted directly into the editor is not
  converted to LF.** It still is not; only the paste override converts
  (`CodeTextView.swift`, `insertText`). The save converts the whole text, as for P2-21.
  Until the file is saved and opened again, a lone CR in the buffer is a line break on
  screen that the line count does not see. Converting on entry was tried in PR 34 and
  dropped after four review rounds (James, 2026-12-30; the change's `plan.md`, Deviations).

Accepted as limits of PR 33, not fixed (James, 2026-12-30). Codex round 5 graded both P2.
The first was measured by Codex in rounds 5 and 6 on the normalizing and line-start code
of both commits, in memory; the second was read from the window lifecycle. Neither was
reproduced in a running app.

- **P2-23 Positions saved by an earlier build can be restored off.** In a file where a line
  ending is directly followed by a character the old comparison joined to it (a combining
  mark; also U+200C and U+1F3FF in Codex's tests; the list is not known to be complete).
  Clean LF or CR file: a bookmark lands one line early. Clean CRLF file: the cursor lands
  one UTF-16 unit late. Unsaved draft of a CRLF file from the old build: a bookmark lands
  one line early. The shift adds up, one for each such ending before the position, and the
  next session save keeps the landed position. PR 33 corrected the line count and does
  not translate old positions (spec C11).
- **P2-24 No message when a BOM-less UTF-16 file gains a mark during quit.** The message
  is a toast in the main window; a save chosen in the quit question after the last window
  closed has no window to show it. The file is written correctly (spec C10).

Reported by Codex round 6 on PR 33, calculated in memory; reproduced by a test of PR 34,
which fixes it:

- **P2-25 (fixed by PR 34) A draft whose text holds a carriage return can reopen with a
  shifted bookmark or cursor.** Restore now moves the saved positions to the same text in
  the converted draft, and drops a bookmark on a line the draft does not have. As found:
  draft restore normalizes the text again (`AppState.swift`, `restoreSession`) and applies
  the saved positions unchanged, so a CR that becomes an LF adds a line above a bookmark
  and a CRLF that becomes an LF takes a unit from before the cursor.

Open, reported by Codex round 7 on PR 34 and left by it (James, 2026-12-30: "Waive and
merge"). Codex checked the byte sequences in memory; neither was reproduced in a running
app. Neither loses text.

- **P2-26 (APPS-102) A save can take a file one byte past the 50 MB open limit.** The save converts a
  lone CR in a CRLF document to CRLF, one byte more. A file that was at the limit is then
  refused on open, reload and session restore (`TextFileReader.swift`, `sizeLimit`;
  `LineEnding.textForSave` does not look at the limit). The file itself is intact.
- **P2-27 (APPS-103) The mark-gained message can give a reason that no longer holds.** For a BOM-less
  UTF-16 document, `write` asks `textForSave` again under the marked encoder, which can
  then choose the converted text; the message still says the text would not be read back
  without a mark (`AppState.swift`, `write`). The saved file is correct.
- Also from that round, P3: no test drives the three places in `write` that ask
  `textForSave` again (the marked form, Convert to UTF-8, the lossy save).

Open, reported by Codex round 4 on PR 36 as already on `main` and not made worse by it.
Reproduced at `0966593` with a temporary test.

- **P2-28 (APPS-105) Save can recreate a file the tab followed and that then moved again.** A tab
  is marked as missing its file. While its close question is open, the moved file is opened, the
  tab follows it, and that file is moved once more. Save then writes the followed name again and
  the tab closes, although the user was only told about the first name (`AppState.swift`,
  `documentsKnownMissing` remembers the tab, not the file).

Reported by Codex on PR 42 as already on `main`; open unless marked.
Read in the code, not reproduced in the app unless an entry says so.

- **P2-30 (fixed by PR 45) An edit a plugin makes in its "saved" event is lost when the save came from a
  close question.** The save tells plugins before it returns, and the tab is then closed without
  looking again for unsaved edits (`AppState.swift`, `requestClose`). Quitting went on in the same
  way. Reproduced with tests in PR 45. It was P3-13 before.
- **P2-31 (fixed by PR 43) A session file that cannot be looked at is taken as absent.** The app then
  starts without the earlier tabs and without a warning, and a later backup can replace the old session if
  access has returned (`AppState.swift`, `restoreSession`). Reproduced with tests in PR 43.
- **P2-32 (APPS-111) Find Next can skip a zero-length match inside a composed character**, because
  it moves on by a whole composed character (`Search.swift`).

Open, found during PR 43 and already on `main`. Read in the code, not reproduced unless an entry
says so.

- **P2-33 (APPS-113) A draft that cannot be read at launch loses its place in the session.** The app
  says so, but does not remember the draft, so a later backup no longer names it (`AppState.swift`,
  `restoreSession`). The draft file stays in `Drafts/`.
- **P2-34 (APPS-114) The session stops naming the last good draft when the Drafts folder cannot be
  searched** and a new draft cannot be written. "Could not look" counts as "gone" (`AppState.swift`,
  `saveSession`). The draft file stays. Reproduced with a test in PR 43 and split out of it.
- Also from round 1, P3: `DraftBackups.prune` forgets a draft it could not look at, so that
  file is never cleaned up.

Open unless marked, reported by Codex rounds 1 and 2 on PR 45 as already on `main`. Read in the code,
not reproduced, unless an entry says otherwise.

- **P2-35 (APPS-115) A plugin's edit on save can land in another tab and be discarded by a quit.**
  Plugin editor calls act on the active tab. If that changed while a question was open, it is not the
  tab being saved, and an earlier Don't Save answer for it drops the edit too (`AppState.swift`,
  `handleTermination`).
- **P2-36 (fixed by PR 48) An edit made while the encoding question is open is marked saved but not
  written**, because the text is taken before the question (`AppState.swift`, `write`). The save now
  stops if the text is not the same after the answer. Shown by tests in PR 48, which answer the
  question in place of the modal window. APPS-116.
- **P2-37 (fixed by PR 49) A reload that changes only the encoding or line endings can mark a plugin's edit
  as saved.** Whether the text differs was decided before the question makes the tab active
  (`AppState.swift`, `handleExternalChange`). When the texts were the same at that comparison, the
  text is now compared again as Reload is applied, and the tab counts as unsaved if it differs. The
  text is left in the tab. Reproduced with tests in PR 49, which change the text inside the
  question. APPS-117.
- **P2-38 (APPS-118) A tab that becomes unsaved during a later quit question is not asked about
  again.** The quit goes through the tabs once (`AppState.swift`, `handleTermination`). The last
  session backup may keep its text as a draft.
- **P2-39 (APPS-119) An edit made while the reload question is open is discarded by Reload without
  being named,** when the file's text differed from the tab's before the question. The question says
  that unsaved changes will be discarded only if the tab was unsaved when the question was built
  (`AppState.swift`, `reloadAlert`). Found while fixing P2-37, not reported by Codex.
  `testReloadShowsTheFileWhenItsTextDifferedFromTheStart` in PR 49 shows the text being replaced.
- **P2-40 (APPS-120) A reload that replaces the text does not send `document.changed` for it, and
  leaves the cached completion words in place.** The replacement, `setTextProgrammatic` in
  `EditorController.swift`, suppresses the edit callbacks, and when word completion is enabled it
  schedules a rebuild of the word cache without clearing it first; the rebuild returns at once for a text over the size limit.
  Reported by Codex round 3 on PR 49 for code that PR no longer has; on `main` it concerns a reload
  whose text differed from the start. Read in the code, not reproduced in the running app.

## Found in the old checkout, already fixed on `main`

Confirmed on `a3e73f2` unless noted. They are fixed between `a3e73f2` and `9c09dc0`; which of
them a given older build has depends on when it was built.

| Problem | Evidence on `a3e73f2` | State on `9c09dc0` |
|---|---|---|
| `editor.setCursor()` with no argument crashes the app | crash reproduced in the test host | fixed; throws a JS error |
| UTF-8 BOM file with one bad byte is damaged on save | probe showed changed bytes | fixed; bytes identical |
| `NOTECLARITY_FRESH_SUPPORT` deleted whatever directory was named | read only | fixed; uses a child folder |
| Test runs wrote the real defaults domain | read only | fixed; file-backed preferences |
| Release tag not pinned to the built commit | read only | fixed; `--target` |
| FIFOs and devices could hang or flood an open | read only | fixed; `TextFileReader` |
| Line-start table stale between two edits in one turn | read only | fixed |

## Not covered

DESIGN.md conformance, accessibility, performance profiling, the gate-kit scripts under
`Scripts/` and `bin/`, and drift between `noteclarity.d.ts` and the host API.
