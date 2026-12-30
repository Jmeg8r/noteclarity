---
change: 2026-12-23-p2-data-integrity
status: accepted
track: T2
intent: ./intent.md
accepted_by: claude
linear: APPS-87
skills_in_force: []
chatprd_review_status: not-run:repo not in chatprd-repos.json
chatprd_review_attempts: 0
---
# Spec: fix the three editor P2 findings

R4 and R5 (plugins) moved to `2026-12-23-p2-plugin-install` after Codex round 5.

## Requirements
- **R1 (P2-01)** A save writes the file a link points to and keeps the link, including when the
  target is missing. Hard-linked names keep the same content. Permissions and extended
  attributes survive. A link and its target open as one tab.
- **R2 (P2-02)** A mixed-ending file shows "Mixed" in the status bar. Its first save asks before
  converting; declining leaves the file untouched. Choosing an ending in the status bar settles
  it without a prompt. Files with one ending never prompt.
- **R3 (P2-03)** The find scope follows every edit. A replace can stop short of the selection
  but never leaves it.

## What is promised, and what is not
Narrowed by James on 2026-12-23, after seven review rounds kept finding new ways for other
programs to interfere with a save.

Promised: R1 to R3, and that a save does not write over a file whose contents differ from what
the document last read or the user last reviewed. That is checked on the
file itself at the write: its device and inode, stamp, contents and change time. A save also
goes to the file the document was read from, not to whatever its name leads to now, with the
cases under "One file per document" asked about.

Permissions, tags and access lists are kept as they are on the file when it is written. A tag or
an access rule changed before the write has noted the file's change time, also while a question
is open, is kept and does not stop the save, unless the rule takes away what the save needs. A
change after that, up to the last check, stops it. The permission bits are part of the stamp, so
bits that differ from the stamp when the write checks them stop it. (Corrected 2026-12-30, finding
P2-12: this section used to say a changed tag always stops the save.)

Not promised, and not to be raised as defects of this change:
- Folders. If another program moves, replaces or swaps a folder on the path while a question is
  open or a save is running, the save may fail, or may land in the folder now at that path.
  This covers questions asked before a save starts (close, quit, reload) and a destination the
  user has just been asked about.
- What another program does to the file between the save's last check and the end of the write,
  including during an in-place write, its read-back, or the putting back of old bytes after a
  failed one. The app checks what it can and treats an unconfirmed in-place write as lost.
- Metadata is copied by path, so a file swapped in at that path in that instant can lend its
  metadata to the saved file.
- Other names of the same file (hard links) created or removed by another program while a
  question is open.

## Design
- **One file per document**: a document is bound to the file its text was read from: the resolved
  path, a stamp (device, inode, size, time, mode, link count) taken from the open file, and a digest of
  its bytes. Watching, reloading, saving and session drafts all use that binding. Background
  checks compare stamps and a save compares the bytes; only different bytes, or a path that now
  leads to another file, lead to a question. The opened name is for
  display, and for plugins while it still leads to that file. A path that now leads to a file
  open in another tab is refused, whatever the path and the bytes say (a hard link keeps the
  path). Another file is never taken up without asking, even for an unedited document, and the
  question names it. "Another file" means a different device and inode reached through a
  different path, or at the same path with other hard links; a new file that another program
  saved over the old one at the same path is an ordinary outside change. Tabs are matched to
  files by device and inode as well as by path, so a file moved since it was read is still its
  document's own file for Save As and for opening.
- **Saving** (`FileSaver`): if the file no longer matches the stamp, the change is reviewed like
  any outside change before anything is written, and checked again just before the write lands.
  The destination is fixed before any question, for Save As when the panel closes.
  The destination is one value made before any question, in Save as in Save As: the folder's
  identity, and the stamp and digest of the file seen there, or that nothing was there. A file
  that appears or disappears while a question is open stops the save. The write opens the
  folder once and reaches the file through that handle (metadata is still copied by path): the folder must be
  the one captured, the file must match the stamp, and its digest is read in pieces, so a
  changed file given its old date back is noticed and the open limit does not apply to saving.
  From that read on the file's change time is watched, which no program can put back; just
  before the rename the name must still lead to that file, unchanged in contents, permissions,
  tags and access lists, and still writable. A new file is created inside the opened folder.
  Read-only files are refused. Then write a temporary file, copy
  the metadata onto it, and rename it into place. A file with more than one hard link, or whose
  metadata cannot be copied, is rewritten in place instead, with the old bytes set aside in a
  scratch file. Afterwards the name must still lead to the file that was written and reading it
  back must give the new bytes; if that fails or cannot be checked, the save fails and the text
  stays unsaved with a draft.
- **Mixed endings**: a flag on the document, set on open, reload and session restore, cleared by
  a save or a menu choice, and stored with session drafts.
- **Find scope**: the editor reports each edit synchronously, and a pure function moves the scope.

## Known limits
- A hard-linked file, or one whose metadata cannot be copied, is rewritten in place, which is
  not crash-safe. After a write error the app tries to restore the old bytes and says so if that
  fails too. A power cut during the write could damage the file.
- Between the last check and the rename there is a brief window in which another program's write
  to the same file would be lost.
- Files are told apart by device and inode. If a document's file is deleted and the system gives
  its inode number to a new file, that file is taken for the document's own.
- A file larger than the open limit that was changed outside the app cannot be reviewed, so
  saving over it is refused; Save As to another name still works.
- A draft from a version before this one does not say which file version it came from, so the app
  asks once before saving over a file that differs.
- Background checks compare stamps, so an outside edit that keeps a file's size and date goes
  unnoticed until the next save, which compares the bytes.
- The original mix of line endings is not kept after conversion.
- Undo, typing or a merged edit that touches the edge of the scope can leave that text outside
  it. Undoing a Replace All, or reloading the file, empties the scope until text is selected again.

