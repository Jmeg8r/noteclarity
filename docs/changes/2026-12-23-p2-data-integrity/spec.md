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
- **Saving** (`FileSaver`): each document remembers the file its name pointed to when it was read,
  and saves go there even if a link is redirected later. The system resolves links, with a
  fallback for a missing target. Read-only files are refused. Then write a temporary file, copy
  the metadata onto it, and rename it into place. A file with more than one hard link, or whose
  metadata cannot be copied, is rewritten in place instead.
- **Mixed endings**: a flag on the document, set on open, reload and session restore, cleared by
  a save or a menu choice, and stored with session drafts.
- **Find scope**: the editor reports each edit synchronously, and a pure function moves the scope.
- **Bundled plugins** (`BundledPluginSeeder`): a record file inside the Plugins folder holds a
  digest of every file in each installed copy. Copies from before the record existed are matched
  against the digests of the versions that were on `main`. If the record is damaged, missing
  plugins are assumed deleted.

## Known limits
- A hard-linked file, or one whose metadata cannot be copied, is rewritten in place, which is
  not crash-safe. After a write error the app tries to restore the old bytes and says so if that
  fails too. A power cut during the write could damage the file.
- The original mix of line endings is not kept after conversion.
- Undo, typing or a merged edit that touches the edge of the scope can leave that text outside
  it. Undoing a Replace All, or reloading the file, empties the scope until text is selected again.
- A bundled plugin deleted before this version returns once more; after that, deletion holds.
- If a plugin is removed and another with the same ID, or a case variant, is approved later, the
  new one finds the old stored data.
