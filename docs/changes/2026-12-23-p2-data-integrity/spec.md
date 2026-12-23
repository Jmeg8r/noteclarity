---
change: 2026-12-23-p2-data-integrity
status: accepted
track: T2
intent: ./intent.md
accepted_by: claude
linear: pending
skills_in_force: []
chatprd_review_status: not-run:repo not in chatprd-repos.json
chatprd_review_attempts: 0
---
# Spec: fix the five P2 findings

## Requirements
- **R1 (P2-01)** A save writes the file a link points to and keeps the link, including when the
  target is missing. Hard-linked names keep the same content. Permissions and extended
  attributes survive. A link and its target open as one tab.
- **R2 (P2-02)** A mixed-ending file shows "Mixed" in the status bar. Its first save asks before
  converting; declining leaves the file untouched. Choosing an ending in the status bar settles
  it without a prompt. Files with one ending never prompt.
- **R3 (P2-03)** The find scope follows every edit. A replace can stop short of the selection
  but never leaves it.
- **R4 (P2-04)** Plugins whose IDs match when letter case is ignored are all refused, as exact
  duplicates already are.
- **R5 (P2-05)** A deleted bundled plugin stays deleted. An unmodified copy is updated and keeps
  its enabled or disabled state. An edited copy is never overwritten, and the user is told once
  per bundled version. An update gains no permission the user had not already granted.

## Design
- **One file per document**: a document is bound to the file its text was read from: the resolved
  path, a stamp (device, inode, size, time, mode, link count) taken from the open file, and a digest of
  its bytes. Watching, reloading, saving and session drafts all use that binding. Background
  checks compare stamps and a save compares the bytes; only different bytes, or a path that now
  leads to another file, lead to a question. The opened name is for
  display, and for plugins while it still leads to that file. A path that now leads to a file
  open in another tab is refused, whatever the path and the bytes say (a hard link keeps the
  path). Another file is never taken up without asking, even for an unedited document, and the
  question names it.
- **Saving** (`FileSaver`): if the file no longer matches the stamp, the change is reviewed like
  any outside change before anything is written, and checked again just before the write lands.
  The destination is fixed before any question, for Save As when the panel closes.
  The destination carries what was seen there to the write: the stamp and digest of the file, for
  an existing Save As target too, and the identity of its folder. The digest is read again in
  pieces just before the write, so a changed file given its old date back is still noticed and
  the open limit does not apply to saving. A new file is created inside the folder as opened at
  the write, which must be the folder that was confirmed.
  Read-only files are refused. Then write a temporary file, copy
  the metadata onto it, and rename it into place. A file with more than one hard link, or whose
  metadata cannot be copied, is rewritten in place instead; afterwards the name must still lead
  to the file that was written, or the save fails and the text stays unsaved.
- **Mixed endings**: a flag on the document, set on open, reload and session restore, cleared by
  a save or a menu choice, and stored with session drafts.
- **Find scope**: the editor reports each edit synchronously, and a pure function moves the scope.
- **Bundled plugins** (`BundledPluginSeeder`): a record file inside the Plugins folder holds a
  digest of every file in each installed copy. Copies from before the record existed are matched
  against the digests of the versions that were on `main`. An update moves the old copy aside,
  checks it again, and puts it back if it was edited meanwhile. The record is written before
  anything is installed, and approval moves only to code matching the app's own copy. If the record is damaged, missing
  plugins are assumed deleted.

## Known limits
- A hard-linked file, or one whose metadata cannot be copied, is rewritten in place, which is
  not crash-safe. After a write error the app tries to restore the old bytes and says so if that
  fails too. A power cut during the write could damage the file.
- Between the last check and the rename there is a brief window in which another program's write
  to the same file would be lost. The same is true of a bundled plugin file that an editor is
  writing through an already open handle while the plugin is updated.
- A file larger than the open limit that was changed outside the app cannot be reviewed, so
  saving over it is refused; Save As to another name still works.
- A draft from a version before this one does not say which file version it came from, so the app
  asks once before saving over a file that differs.
- Background checks compare stamps, so an outside edit that keeps a file's size and date goes
  unnoticed until the next save, which compares the bytes.
- If the install record cannot be written, the app says so, and a bundled plugin deleted before it
  can be written may return. It returns in its last on or off state with no new permission.
- If the app is stopped between recording and installing a bundled plugin, that plugin counts as
  deleted; if stopped right after an update, the plugin asks for approval again.
- The original mix of line endings is not kept after conversion.
- Undo, typing or a merged edit that touches the edge of the scope can leave that text outside
  it. Undoing a Replace All, or reloading the file, empties the scope until text is selected again.
- A bundled plugin deleted before this version returns once more; after that, deletion holds.
- If a plugin is removed and another with the same ID, or a case variant, is approved later, the
  new one finds the old stored data.
