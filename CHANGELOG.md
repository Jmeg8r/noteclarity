# Changelog

## 2.1.1 — 2026-12-31

Two fixes for cases in which work could be lost.

### Fixed
- If the saved session cannot be looked at when the app starts, for example because its disk is not
  connected yet, the app no longer treats it as missing. It keeps the session, pauses session backups
  until the next start, and says so. Before, a later backup could replace the session.
- If a tab counts as unsaved again as soon as a save made for closing it or for quitting has
  finished, the tab stays open or the quit stops, and a message says why. This happens when a plugin
  changes the tab's text after the file is written and before the save finishes, for example in its
  `document.saved` handler before that handler returns. Before, closing the tab lost such a change,
  and quitting could leave it only in a session draft.
- The tab also stays open if the app finds, right after such a save, that its file cannot be found.

### Known issues
- While session backups are paused, unsaved text is not backed up. The usual save questions still
  appear, but quitting does not go back to a tab that becomes unsaved during a later question.
- If `session.json` is a link that leads nowhere, session backups pause at every start until the link
  is repaired or removed.
- If the app cannot reach its storage folder on a first start, it may speak of a previous session
  although there is none.
- A draft that the app cannot reach can still drop out of the restored session. Its file may remain in
  `Drafts/` for manual recovery.
- If the active tab changes while a save question is open, a plugin's change on save can land in that
  other tab, and closing or quitting does not stop for it.
- After the last window has closed, the message about a tab that stayed open cannot be seen.
- A plugin that changes the text on every save keeps its tab open each time you choose Save. When
  you close a single tab, Don't Save still closes it.
- The other known issues of 2.1.0 still apply, except the one about a plugin's change while closing a
  tab.

## 2.1.0 — 2026-12-31

Improves file safety and adds checks for changes to approved plugins.

### Saving and opening files
- Saving keeps symbolic links, hard links, permissions and extended attributes such as Finder
  tags. Read-only files are refused.
- Text that does not fit the file's encoding is no longer replaced silently: the app offers to
  convert to UTF-8, save with losses, or cancel.
- Files with mixed line endings show "Mixed". The first save asks before converting them, unless
  you have already chosen an ending in the status bar.
- UTF-16 files without a byte-order mark are kept that way in most cases. The app may add a mark
  when saving, to help recognise the encoding on reopening.
- If a file disappears during a close or quit question, Save stops and keeps the tab open, unless
  the tab was already marked as missing its file before the questions began.
- Opening, reloading and restoring files from disk is limited to 50 MB. When you open a file
  directly, the app asks first if its content looks binary.

### Tabs and sessions
- Sessions saved by 2.1.0 look for the original file when reopening an unedited tab, even if a
  link has changed. Older sessions still reopen files by name.
- A damaged session file is set aside for recovery when possible, and existing drafts are kept.

### Plugins
- New approvals cover `plugin.json` and the main script. Changes to either normally require another
  review when the plugin next loads. Approvals from 2.0.0 carry over to the installed code when
  its permissions match. An untouched bundled plugin can also keep its approval through an
  update that requests no new permissions.
- The app updates recognised, unmodified bundled plugins and keeps edited copies. Plugins deleted
  before this upgrade may return once. After the app records an installation, deleting that
  plugin keeps it removed.
- Plugins whose IDs differ only in letter case are refused.
- Panels without the `network` permission run in WebKit's Lockdown Mode, and the app asks before
  any panel opens a web link.
- `net.fetch` uses https only, apart from http to this Mac for development tools.

### Editing and appearance
- Find Next now moves on between line-start and line-end matches such as `^` and `$`.
- New look, with new colours, a new icon, and the Iosevka Term and Iosevka Aile fonts included.

### Known issues
- A document can grow beyond 50 MB when saved. The file remains intact, but NoteClarity cannot
  reopen it while it exceeds that limit.
- Hard-linked files, and files whose metadata cannot be copied, are saved in place. A crash or
  power failure during that write can damage the file.
- If a plugin changes the text right after a save made while closing a tab, that change can be lost.
- Opening a file while a Save As question is open can leave two tabs on one file.
- A session backup taken during a Save As question can temporarily remember a destination you
  later cancel.
- Some bookmarks and cursor positions saved by earlier versions may shift in files that have
  combining characters directly after line endings.
- The editor has been seen starting scrolled sideways after a relaunch.
- More findings are tracked in the
  [December 22 review](https://github.com/Jmeg8r/noteclarity/blob/main/docs/reviews/2026-12-22-adversarial-review.md).

## 2.0.0 — 2026-07-20

Daily-driver hardening + distribution. Zero third-party dependencies, as ever.

### Added
- **External file-change detection**: clean documents silently reload when their file
  changes on disk (setting, default on); dirty documents prompt Reload / Keep Mine;
  deleted/moved files keep the buffer, flagged with a tab warning badge. Plus a
  `File ▸ Reload from Disk` command and a foreground re-check when the app activates.
- **Bookmarks**: toggle via gutter click or ⌘F2, cycle with F2/⇧F2, persisted in the
  session.
- **Changed-line bars**: Notepad++-style gutter markers — orange for lines edited since
  the last save, green once saved.
- **Document-word autocompletion**: native completion popup fed by the words already in
  the document (⌥Esc; optional auto-popup) — off by default, Settings ▸ Editor.
- **Check for Updates**: manual menu command plus a weekly auto-check against GitHub
  releases (opt-out in Settings ▸ General). Silent on failure; only alerts when it has
  something to say.
- **App icon** (generated placeholder — brand-green tile).
- **CI** (GitHub Actions: Debug + Release builds and an archive dry-run on every PR) and
  a committed shared Xcode scheme.
- **Release pipeline**: `Scripts/release.sh` — archive → Developer ID export → notarize →
  staple → DMG, with publishing gated behind an explicit `--publish` flag.

### Fixed
- **Draft backups are crash-safe**: the session writer no longer wipes the drafts
  directory before rewriting it (a crash in that window silently lost unsaved buffers),
  stray cleanup runs only after the session file commits, and a failed rewrite keeps the
  previous good backup referenced. Document identity now persists across relaunches so
  backup filenames stay stable.

### Changed
- Bundle id is now `com.jmeg8r.noteclarity` (was the `com.example` placeholder), with a
  one-time automatic migration of settings, recents, and plugin permission grants.
- Release builds sign with Developer ID under the hardened runtime (single entitlement:
  `allow-jit` for the JavaScriptCore plugin host). Debug ⌘R builds are unchanged.
- Version numbers are single-sourced from the Xcode project.

## 1.0 — 2026-07-20

Initial release: native macOS Notepad++-style editor — tabs, TextKit 2 editor with
line-number gutter and OVR mode, regex syntax highlighting for 10 languages,
find/replace with regex, encoding and line-ending conversion, session restore, function
list, information-dense status bar, light/dark theming, and a JavaScriptCore plugin
system with WKWebView panels and three bundled plugins.
