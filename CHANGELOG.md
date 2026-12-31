# Changelog

## 2.1.0 — 2026-12-31

Keeps your text and files safer, and holds plugins to what you approved.

### Saving and opening files
- A save follows a link to the real file and keeps the link, hard links, permissions and
  extended attributes such as Finder tags. Read-only files are refused, not replaced.
- Text that does not fit the file's encoding is no longer replaced silently: the app offers to
  convert to UTF-8, save with losses, or cancel.
- A file that mixes line endings shows "Mixed" and asks before a save converts it.
- A UTF-16 file without a byte-order mark is kept that way where the app can still recognise it.
- Choosing Save in a close or quit question no longer recreates a file that was moved away while
  the question was open.
- Files over 50 MB are not opened, and files that look binary ask first.

### Tabs and sessions
- A tab without unsaved edits reopens with the file it had, even if a link to it was redirected
  while the app was closed. If that file cannot be found, the tab is skipped with a message.
- A damaged session file is set aside instead of being replaced, and draft files stay available
  for recovery.

### Plugins
- An approval is bound to the plugin's `plugin.json` and main script. If either changes, the
  plugin is switched off until you review it. The exception is an update the app makes to a
  bundled plugin you have not edited, when it asks for nothing new.
- Untouched bundled plugins are updated with the app, edited copies are kept, and deleted ones
  stay deleted.
- Plugins whose IDs differ only in letter case are refused.
- Panels without the `network` permission run in WebKit's Lockdown Mode, and the app asks before
  any panel opens a web link.
- `net.fetch` uses https only, apart from http to this Mac for development tools.

### Editing and appearance
- Find Next no longer sticks on matches of zero length, such as `^` or `$`.
- New look, with new colours, a new icon, and the Iosevka Term and Iosevka Aile fonts included.

### Known issues
- Opening a file while a Save As question is open can leave two tabs on one file.
- The editor can start scrolled sideways after a relaunch.
- The open findings are listed in `docs/reviews/2026-12-22-adversarial-review.md`.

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
