---
change: 2026-12-23-p2-data-integrity
status: accepted
track: T2
intent: ./intent.md
linear: pending
---
# Plan: fix the five P2 findings

## Files that change
- New: `NoteClarity/App/FileSaver.swift`, `NoteClarity/PluginSystem/BundledPluginSeeder.swift`,
  `NoteClarityTests/FileFidelityTests.swift`, `NoteClarityTests/PluginInstallTests.swift`
- Changed: `AppState.swift`, `TextModel.swift`, `Search.swift`, `EditorController.swift`,
  `StatusBarView.swift`, `PluginManager.swift`, `README.md`

## Order of work
1. James accepts evals.md.
2. Red commit, subject starting `test(p2): red`: the tests, plus the seams they need with
   today's behaviour.
3. Fix commits, one for saving and line endings, one for find scope, one for plugins. README.
4. Full suite, PR, Codex review, merge.
5. Mark the P2s fixed in PR 26, get its Codex review, merge it.

## Risks
- Every save goes through new code. The tests cover links, hard links, metadata, and plain files
  in all three line-ending styles.
- The mixed-endings prompt is a new interruption, once per affected file.

## Agent pattern
none

## Proof
evals.md. Prototype, uncommitted: with today's behaviour the new tests fail for all five
findings; with the fixes all 111 tests in the suite pass.

## Options not taken
- `FileManager.replaceItemAt` for saving, as the review suggested: a probe showed it changes
  permissions from 640 to 600.
- Keeping each line's own ending: needs per-line tracking through edit and undo.
- A toast instead of a prompt for mixed endings: easy to miss, and the change is not reversible.
- Rejecting uppercase plugin IDs: would break existing plugins that use them.
- Storing the install record in preferences: emptying the Plugins folder would no longer
  reinstall the bundled plugins.

## Deviations
- Codex round 1 failed the first version with 2 P1s and 15 P2s. The two P1s were in the new link
  handling: a redirected link, and `..` after a linked folder, could send a save to another file.
- Fixed beyond the five findings, because the review graded them P2 on the same paths: plugins
  heard the old name after Save As, cancelling a quit kept earlier "Don't Save" answers, and Keep
  Mine cleared the find-in-selection limit.
- New behaviour: saving a read-only file is refused. Before, it was replaced.
- `CLAUDE.md` and `README.md` now state the bundled-update exception to the grant rule.
- Codex round 2 failed with 2 P1s and 9 P2s. Most came from each step resolving the file again,
  so documents are now bound to the exact file they read (see spec, "One file per document").
- New behaviour: Save As onto a file open in another tab is refused, and a session holding one
  file under two names is restored as one tab.
- Codex round 3 failed with 1 P1 and 10 P2s; a first attempt was stopped by the service without a
  verdict and is not counted. The P1: Save As fixed its destination after its questions, not before.
- Touching a file, or changing its permissions, no longer asks anything when the bytes are the same.
- Codex round 4 failed with 10 P2s and no P1. Decision at that point: continue, because each fix
  was small and inside the design; if round 5 blocks, the plugin work moves to its own PR.
- Drafts now get a new file name on every backup, and a save re-reads the file it replaces.
- Codex round 5 failed with 9 P2s and no P1: six in saving, three in plugin install. As decided
  after round 4, the plugin work (R4, R5) moves to its own change and PR, which needs evals
  accepted by James; this change keeps R1 to R3.
- Four of the six saving findings had one cause: the save kept only a stamp of what it had
  checked. The destination now carries the file's stamp and digest and its folder's identity to
  the write (see spec, "Saving").
- New behaviour: a document, edited or not, whose path now leads to another file is asked about
  by name; it is no longer reloaded silently.
- The plugin code, its tests and its README and CLAUDE.md text were removed from this branch
  after James accepted the reopened evals. `PluginInstance.swift` keeps its one line: plugins are
  given the path of the file a document is bound to. The lines above that mention plugins
  describe the work as first planned.
- Codex round 6 failed with 6 P2s and no P1, all in saving. Decision: change the design of the
  write. The destination is made once before any question, and the saver opens the folder and
  the file once and does every check and the write through those handles (see spec, "Saving").
  Files are matched by device and inode wherever a path was compared.
- New behaviour: a document whose path becomes a hard link to another file is asked about, and a
  save stops if its file appears or disappears while a question is open.
- Codex round 7 failed with 6 P2s and no P1. James narrowed the scope (see spec, "What is
  promised, and what is not"). Fixed inside it, as mistakes of the round 6 change: opening a
  file that was moved now makes its tab follow it, and a cancelled Save As leaves the document
  with its own file. Outside it: metadata taken by path after a folder move, timing inside an
  in-place write and its rollback, and folders swapped during a question.
