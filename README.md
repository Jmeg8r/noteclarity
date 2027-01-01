# NoteClarity

A native macOS text/code editor — a spiritual clone of Windows **Notepad++**, rebuilt with
macOS conventions: SwiftUI shell, TextKit 2 editor, an information-dense status bar, the
signature green accent, and a **real, extensible plugin system** running community plugins
in JavaScriptCore with WKWebView panels.

Zero third-party dependencies. Apple system frameworks only.

- **Minimum OS:** macOS 14 (Sonoma) · **Xcode:** 16 or newer
- **Bundle id:** `com.jmeg8r.noteclarity`

---

## Build & run

1. Open `NoteClarity.xcodeproj` in Xcode.
2. Select the **NoteClarity** scheme (auto-created) and press **Run** (⌘R).

That's it — no packages to resolve, no scripts, no network. Debug signing is
ad-hoc ("Sign to Run Locally"), so no team account is needed. Release archives
sign with Developer ID + hardened runtime via `Scripts/release.sh` (see the
script header for the one-time notarization setup).

Command line equivalent:

```sh
xcodebuild -project NoteClarity.xcodeproj -scheme NoteClarity -configuration Debug build
```

Run automated tests with `bash Scripts/test.sh` (optional Xcode arguments, such
as `-derivedDataPath /tmp/nc-derived`, follow the script name). It uses a unique
test-host bundle identifier so AppKit preferences cannot collide with the
installed app. The scheme selects a fresh child under `/tmp/noteclarity-tests-support`,
keeps app preferences in that profile's `preferences.plist`, and suppresses
automatic update checks and bundled plugin startup. Tests create synthetic
plugins explicitly. Raw `xcodebuild test` with the production bundle identifier
fails the profile-isolation assertion; use the script or supply a unique
`NOTECLARITY_BUNDLE_ID` yourself.

For other isolated verification, `NOTECLARITY_SUPPORT_DIR` moves settings,
recents, grants, plugins and session data together. `NOTECLARITY_FRESH_SUPPORT=1`
creates a unique child instead of deleting existing evidence. It never imports
the old production defaults domain. Keep `NOTECLARITY_UPDATE_API` pointed at a
local fixture when checking update behavior.

Bundled plugin sources use TypeScript 5.5.4. After editing `src/main.ts`, run
`bash Scripts/check-plugins.sh --write` to regenerate shipped JavaScript. CI
runs the same script in check mode and rejects source/artifact drift.

On first launch the app copies the three bundled plugins into
`~/Library/Application Support/NoteClarity/Plugins/` and enables them. The Markdown
Preview (right panel) and Document Statistics (bottom panel) open automatically;
JSON Formatter adds commands to the **Plugins** menu. Later launches update copies you
have not edited, keep the ones you have, and leave deleted ones deleted. To get the
originals back, quit the app, move any edited copies out of that folder, remove
`.bundled-plugins.json` from it, and reopen the app. If an original does not come back, an
earlier run may have been unable to record its plugins. Resolve any error the app shows about
bundled plugins, let it start once without one, then quit, remove `.bundled-plugins.json`
again and reopen. A plugin you had switched off stays off. One you had approved with a
different `plugin.json` or main script is switched off too, and asks for your approval when
you enable it; only an approval from an early version of the app, which did not record the
code it was for, carries over.

---

## Feature overview

| Area | What ships |
|---|---|
| Tabs | Multi-tab editing, dirty indicators, close-others, drag-and-drop file open, Finder/dock open, Recent Files |
| Editor | TextKit 2, line-number gutter, current-line highlight, monospaced fonts, zoom (25–400 %), word wrap, spaces-or-tabs indentation, overwrite (OVR) mode via the Insert key or status bar |
| Highlighting | Rule/regex tokenizers for Plain Text, JSON, Markdown, JavaScript, TypeScript, Python, Swift, XML, HTML, Shell — auto-detected by extension/shebang, overridable per document |
| Find & Replace | Regex (with `$1…$n` templates), match case, whole word, in-selection scope, next/prev, Find All (multi-select), Replace All with match count |
| Encodings | UTF-8, UTF-8 BOM, UTF-16 LE/BE with or without a byte-order mark (a file keeps the form it was opened in; one whose bytes could not be recognised as the same encoding without a mark is saved with one, with a message in the window; a save made after the last window has closed shows none), ISO-8859-1 read fallback; convert from the status bar; a save asks before it converts or replaces characters the encoding cannot hold; if the text is still different at the answer Convert to UTF-8 or Save Lossy because it changed while the question was open, nothing is saved, and a message says why while a main window is open |
| Line endings | LF / CRLF / CR detect, display, convert (text read from a file is LF in the buffer; the ending is applied on save, which first converts any CR or CRLF that reached the buffer another way, unless the file would then not read back as the same text). A file that mixes endings shows "Mixed" and asks before a save converts it |
| Saving | Follows symlinks to the real file and keeps the link, hard links, permissions and extended attributes such as Finder tags. Read-only files are refused, not replaced |
| Session | Reopens previous tabs, unsaved (draft) buffers, cursor positions, bookmarks, and panel layout on launch; drafts are rewritten crash-safely (no destructive wipe). A tab without unsaved edits comes back with the file it had, looked for by device and inode where its name and its recorded path lead. At the recorded path the inode alone is enough if the resolved path is byte for byte the recorded one, because a disk can get another device number. If it is at neither, a file saved anew at that path is taken when the name still leads to exactly that path, unless the new file has other hard links or another tab found it as its own. If no such file is found, or it cannot be read, the tab is skipped with a message. Messages from the launch are shown for a few seconds once the main window is there; when there are many, some may not fit in it. A session that did not record the file and its version reopens by name. If a tab with unsaved edits has the same file, only that tab comes back. In a file where a line ending is directly followed by a combining mark or a similar joining character (a zero-width non-joiner, an emoji modifier), a bookmark or cursor position saved by an earlier build can be restored off, by one line or one character for each such line ending before it |
| File watching | Clean documents auto-reload when their file changes on disk (setting, default on); dirty documents get a Reload / Keep Mine prompt; deleted files keep the buffer with a tab warning badge; File ▸ Reload from Disk |
| Bookmarks & change bars | Gutter bookmarks — click the gutter or ⌘F2 to toggle, F2/⇧F2 to cycle — plus Notepad++-style changed-line bars (orange = unsaved edit, green = saved) |
| Autocomplete | Document-word completion via the native popup (⌥Esc; optional auto-popup while typing) — Settings ▸ Editor, off by default |
| Updates | NoteClarity ▸ Check for Updates…, plus a weekly auto-check against GitHub releases (opt-out in Settings ▸ General) |
| Sidebar | Function List (regex symbol extraction for Swift, Python, JS/TS; click to jump) + open/recent files; hosts plugin panels declaring `location: "left"` |
| Status bar | Ln/Col · selection chars+lines · length/words/lines · language · encoding · EOL · INS/OVR · zoom — the last five are clickable |
| Theming | Light + Dark first-class via asset-catalog semantic colors; System/Light/Dark override in Settings, the View menu, and the toolbar; Notepad++-green accent (or follow the system accent) |
| Plugins | JavaScriptCore extension host, WKWebView panels, permission gating, Plugin Manager UI — see below |

Recovery files are deliberately retained: after a damaged session index,
unreferenced or unreadable files in `Drafts/` remain available for manual
recovery across later launches. Each damaged index gets a unique
`session.json.corrupt-…` name. If it cannot be looked at, read or
preserved, automatic session writes pause for that run and the app explains why. The editor's
50 MB limit applies to opening, reloading and restoring on-disk files.
Saving does not apply it: the file on disk is checked in pieces, so a document
that grew past the limit can still be saved.

---

## Architecture

```
NoteClarity/
├── App/            NoteClarityApp (scenes, menus), AppDelegate, AppState (hub), AppSettings,
│                   AppProfile (settings/data profile selection), DraftBackups, TextFileReader
│                   (bounded open/reload reads), FileWatcher, UpdateChecker, DefaultsMigration,
│                   Typography
├── Models/         TextModel (FileEncoding, LineEnding, Language, Debouncer, SemVer, WordCompletion),
│                   LineMarkers (bookmarks + change bars)
├── Editor/         CodeTextView (TextKit 2 NSTextView), EditorController (per-tab stack),
│                   LineNumberRulerView, EditorTheme (asset-catalog colors)
├── Highlighting/   SyntaxHighlighter protocol, RegexHighlighter, LanguageRules (+ symbols)
├── Search/         SearchEngine + find/replace operations (AppState extension)
├── UI/             MainWindowView, TabBarView, StatusBarView, FindBarView, SidebarView, SettingsView
└── PluginSystem/   PluginManager, PluginInstance (JSContext bridge), PanelController (WKWebView),
                    PluginPolicy (manifest validation, path containment, grant store),
                    PluginModels (manifest/permissions/events)
```

```mermaid
flowchart TD
    UI[SwiftUI shell: UI/] --> AppState[AppState hub]
    GH[GitHub releases] -->|UpdateChecker, weekly| AppState
    AppState -->|one per tab| Editor[EditorController + CodeTextView]
    Editor --> HL[Highlighting]
    AppState --> Support[(Application Support: session, drafts, Plugins)]
    AppState -->|events| PM[PluginManager]
    PM -->|permission checks| Policy[PluginPolicy]
    PM -->|messages| Panels[PanelController WKWebView]
```

<!-- archify:start -->
### System map

![System map](docs/diagrams/noteclarity.architecture.svg)

Interactive: [`docs/diagrams/noteclarity.architecture.html`](docs/diagrams/noteclarity.architecture.html)
— search, trace routes, compare roles. Source of truth is the typed IR
[`noteclarity.architecture.json`](docs/diagrams/noteclarity.architecture.json); edit that, never the HTML.
<!-- archify:end -->

Key decisions:

- **One `EditorController` per document.** Each tab owns its own `NSScrollView` +
  TextKit 2 `NSTextView` + ruler + `UndoManager`. Tab switches re-parent the scroll view,
  so undo history, caret, and scroll position survive for free.
- **`SyntaxHighlighter` is a protocol** taking a string and returning colored spans.
  The shipped `RegexHighlighter` computes off the main thread (generation-checked); a
  tree-sitter implementation can be swapped in later without touching the editor.
- **The buffer is LF for text read from a file.** Endings are detected on open and
  re-applied on save, which makes EOL conversion a metadata flip. A carriage return that
  reaches the buffer afterwards (a replacement, typed or inserted text) stays there and is
  converted at the save, unless the file would then not read back as the same text.
- **Plugins are isolated.** Each plugin gets its own `JSContext`; the `noteclarity`
  API is built from native blocks so the JS surface matches `Plugins/noteclarity.d.ts`
  exactly. Permission checks run on every call and throw into the plugin's context.

---

## The plugin system

### Package layout

A plugin is a folder in `~/Library/Application Support/NoteClarity/Plugins/<plugin-id>/`:

```
plugin.json      # manifest
main.js          # compiled extension-host entry (from TypeScript)
panel.html       # optional, if the plugin contributes a webview panel
src/             # optional TypeScript sources (for reference / community devs)
```

### Manifest (`plugin.json`)

```json
{
  "id": "com.example.jsonformatter",
  "name": "JSON Formatter",
  "version": "1.0.0",
  "apiVersion": "1.0",
  "author": "Community Dev",
  "description": "Pretty-print or minify JSON in the current selection or document.",
  "main": "main.js",
  "permissions": ["editor.read", "editor.write", "commands", "menu"],
  "contributes": {
    "commands": [{ "id": "jsonFormatter.pretty", "title": "Format JSON" }],
    "menus":    [{ "command": "jsonFormatter.pretty", "location": "plugins" }],
    "panels":   []
  }
}
```

### Permissions

Calls into a capability the manifest didn't request (or the user didn't grant) **throw**
inside the plugin. Grants are surfaced on first enable and stored **bound to the
plugin's code identity** (a digest of `plugin.json` + the entry point): if either file
or the requested permission set changes, the plugin is disabled until you review and
re-enable it. The exception is an update the app makes to a bundled plugin you have not
edited: its approval carries over if it asks for nothing new. Manifests are validated before load — IDs are ASCII reverse-DNS style
(letters/digits joined by `.`/`-`/`_`), `main` must be a relative path inside the
plugin folder, `apiVersion` must be supported, and duplicate plugin IDs (letter case ignored) refuse to load.

| Permission | Gates |
|---|---|
| `editor.read` | `editor.getText/getSelection/getCursor/getLineCount/getFilePath/getLanguage` |
| `editor.write` | `editor.setText/replaceSelection/setCursor/insertAt/setLanguage` |
| `commands` | `commands.register/execute` |
| `menu` | `menu.addItem` |
| `ui.panel` | `ui.registerPanel` |
| `ui.dialog` | `ui.showDialog` |
| `fs.read` / `fs.write` | `fs.readFile` / `fs.writeFile` |
| `network` | `net.fetch` — **https only** (plus http to localhost for dev tools) |
| `storage` | `storage.get/set` |

Ungated: `ui.showNotification`, `events.on/off`, `console.log`, and
`context.readResource` (reads only inside the plugin's own folder; containment is
symlink-resolved).

Panels render the plugin's local HTML and nothing else: without the `network`
permission all http(s)/websocket subresource loads are blocked and WebRTC and
WebTransport are unavailable (the panel runs in WebKit's Lockdown Mode, which also
turns off features such as WebGL). In-panel navigation is refused. An `https` link
opens in the default browser only after the user confirms the address. Bridge messages
are accepted only from the panel's own main frame.

### Lifecycle

1. On launch (and on **Plugins ▸ Reload Plugins**) the host scans the Plugins directory
   and reads each `plugin.json`.
2. For each *enabled* plugin it creates a `JSContext`, injects `noteclarity`, evaluates
   `main.js`, and calls `activate(context)`.
3. Manifest `contributes.commands`/`menus` populate the **Plugins** menu; runtime
   `menu.addItem` and `ui.registerPanel` contributions appear immediately.
4. Disabling calls `deactivate()` (if exported), tears down the context, and removes
   panels/menu items live.

`activate` may be a top-level function, `exports.activate`, or `module.exports.activate`.

#### The activate context

```ts
interface ExtensionContext {
  pluginId: string;
  pluginPath: string;     // the plugin's install folder
  storagePath: string;    // the plugin's persisted-storage JSON file
  appVersion: string;
  readResource(relativePath: string): string;  // read a file shipped in the plugin folder
}
```

### Events

`document.opened` (also fired when a tab becomes active), `document.changed`,
`document.saved`, `selection.changed`, `language.changed`. Payloads carry
`path`/`language`/`length` (document events) or `start`/`end`/`length` (selection).
Change and selection events are debounced (~250 ms / ~120 ms). All offsets across the
API are UTF-16 code units — the same units JavaScript strings use.

An edit that a `document.saved` handler makes to the document being saved, before it
returns, is not part of that save, so the document counts as unsaved again. If the save
came from the question asked when closing or quitting, the tab stays open and a message
says why. The message is shown in the main window, so it is not seen after the last one
has closed.

### Panel message protocol

Panels are WKWebViews. All messages must be JSON-serializable.

- **Panel → host:** call `window.noteclarity.postMessage(msg)` inside `panel.html`.
  Every callback the plugin registered via `PanelHandle.onMessage(cb)` receives `msg`.
- **Host → panel:** the plugin calls `PanelHandle.postMessage(msg)`; the host evaluates
  `window.__noteclarity_receive(msg)` in the webview. Define that global in your panel.
  Messages sent before the page finishes loading are queued, not dropped.

The conventional handshake (used by the bundled plugins): the panel posts
`{ type: "ready" }` from its inline script; the plugin responds with initial content.

---

## Write your first plugin

A minimal "Uppercase" plugin, from contract to working install:

1. **Create the folder** `~/Library/Application Support/NoteClarity/Plugins/com.you.uppercase/`
   (the Plugin Manager's "Reveal Plugins Folder in Finder" button takes you there —
   `noteclarity.d.ts` sits alongside for editor IntelliSense).

2. **`plugin.json`:**

   ```json
   {
     "id": "com.you.uppercase",
     "name": "Uppercase",
     "version": "1.0.0",
     "apiVersion": "1.0",
     "main": "main.js",
     "permissions": ["editor.read", "editor.write", "commands", "menu"],
     "contributes": {
       "commands": [{ "id": "uppercase.selection", "title": "Uppercase Selection" }],
       "menus":    [{ "command": "uppercase.selection", "location": "plugins" }]
     }
   }
   ```

3. **`src/main.ts`** (authored against the contract):

   ```ts
   /// <reference path="../../noteclarity.d.ts" />
   function activate(context: any): void {
     noteclarity.commands.register("uppercase.selection", () => {
       const sel = noteclarity.editor.getSelection();
       if (sel.text.length === 0) {
         noteclarity.ui.showNotification("Select some text first.");
         return;
       }
       noteclarity.editor.replaceSelection(sel.text.toUpperCase());
     });
   }
   function deactivate(): void {}
   ```

4. **Compile** (any tsc works; no bundler needed):

   ```sh
   tsc src/main.ts --outFile main.js --target ES2019 --lib es2019,dom
   ```

   No TypeScript installed? `main.js` can simply be hand-written JavaScript with the
   same shape — the host only ever loads `main.js`.

5. **Load it:** in NoteClarity choose **Plugins ▸ Reload Plugins**, then enable
   *Uppercase* in **Settings ▸ Plugins**. You'll be shown the requested permissions
   once; the grant is stored. Your command now lives in the Plugins menu.

Want a panel? Request `ui.panel`, ship a `panel.html`, and in `activate`:

```ts
const panel = noteclarity.ui.registerPanel({
  id: "mypanel",
  title: "My Panel",
  location: "right",                                // "left" | "right" | "bottom"
  html: context.readResource("panel.html"),
});
panel.onMessage((msg) => { /* from the webview */ });
panel.postMessage({ type: "hello" });               // to the webview
panel.reveal();
```

Study the three bundled plugins (each ships `src/main.ts`) — together they exercise
every API group: **Markdown Preview** (panels, events, bridge), **JSON Formatter**
(commands, menus, editor read/write), **Document Statistics** (panels, selection events).

---

## Notes & limits (v2.0)

- Syntax coloring is regex-based (fast, dependency-free) and intentionally not a full
  parser; token coloring pauses above ~1.5 MB per document.
- Bundled plugins are granted their manifest permissions when first installed (they ship
  inside the app), and an update that asks for more needs your approval; hand-installed plugins always get the permission prompt on first enable.
- The app is unsandboxed so plugins' `fs`/`network` capabilities behave as documented
  (this also rules out Mac App Store distribution — direct download only). The hardened
  runtime is enabled with a single entitlement (`allow-jit`, for the JavaScriptCore
  plugin host).
- Bare F2 is intercepted as brightness on most Mac keyboards unless "Use F1, F2, etc. as
  standard function keys" is enabled — use Fn+F2 or click the gutter.
- Changed-line bars are touch-tracked, not content-diffed (undo does not clear them —
  same as Notepad++), and reset on reload/restart.
- Still deferred (v2.1+): column/block selection & multi-cursor (beyond Find All's
  multi-selection), code folding, document map/minimap, macro record & replay, split view.
