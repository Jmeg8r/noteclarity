---
change: 2026-12-30-reopen-own-file
status: accepted
track: T1
intent: ./intent.md
linear: APPS-104
---
# Plan: a tab reopens with the file it had

## Files that change
- `NoteClarity/App/AppState.swift`, `restoreSession`
  - New `ownFile(of:)` looks for each entry's own file without reading contents. It runs for
    every entry before any is opened, so R2 can refuse a file that another tab recognises.
  - New `reopen` picks the file by R1 to R3, reads it once, compares it with the one that was
    found, and returns the name the tab gets.
  - The active tab is restored by document, not by position.
- `NoteClarity/App/FileSaver.swift`, `isSameFile`: compares paths by bytes before it compares files.
- `NoteClarity/App/AppState.swift`, `showToast`, and `NoteClarity/UI/MainWindowView.swift`: messages
  are counted down from when the main window first appears.
- `NoteClarityTests/SessionReopenTests.swift`: new, twelve tests, and `SessionReopenReviewTests`
  in the same file for cases from the reviews. `StartupMessageTests.swift`: new, one test.
- `README.md`: the Session row says which file a tab comes back with.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-11.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (seven fail on behaviour, five controls pass)
2. The fix. → verify: the class, then the full suite
3. The documents. → verify: the text checks in evals.md
4. Pull request, forge gate, Codex.

## Risks
- A tab whose link was redirected on purpose while the app was closed reopens with the old file.
  A message says so, and the user can open the link again.
- A file that was replaced by one with other hard links (some backup tools make them) is not
  reopened, where `main` would have. A message says so. An open tab treats such a file as a
  different one too.
- At the recorded path the inode alone is enough if the resolved path is byte for byte the recorded
  one, because a disk can get another device number when it is mounted again. A different disk with the same path and the
  same inode number would be taken for the same file, even if another tab recognises it.
- A file saved anew under the same name with other capitals, while the app was closed, is skipped
  with a message, where `main` would have reopened it on a disk that ignores capitals. James chose
  this over a check of every folder on the path ("Use the strict rule").
- Away from the recorded path the device number has to match too. If a file was moved, its link was
  pointed at the new place, and its disk also got another number, the tab is skipped with a message,
  where `main` would have reopened it.
- The same goes for a file that was moved, had its link pointed at the new place, and was then saved
  anew there: nothing shows that it is the tab's file.
- A folder on the path that was moved, with a link left in its place, still works while the file
  itself is the same one. If the file was also saved anew there, the tab is skipped with a message.
- When a session has very many tabs that need a message, not all messages fit in the window at once,
  and one about a skipped tab can go unseen. `main` shows fewer messages, so this change makes it
  more likely. Accepted by James.

## Agent pattern
none

## Proof
- P1: the tests that describe the finding fail on the code before the change, on behaviour.
- P2: all twelve new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Merge `fix/session-reopen-p2-11`.** Its rule took any file at the old path, which let one tab
  take the file of another (Codex round 3 on PR 36). Git also counts it as merged already.
- **Keep the link's name on the tab and change Copy Path and Reveal in Finder.** Every command that
  uses the name would have to know about the difference. With the file's own name none has to.
- **Require the same device number at the recorded path.** A hard-linked file that was edited while
  the app was closed would not be reopened once the disk has another number.

## Deviations
- After Codex round 1 on PR 38: the recorded path is compared as a file, not as text, so a file saved
  anew with other capitals is reopened. The message about the file's own name is shown after all
  tabs are restored, and only if the tab is there. The README said more about files of other tabs
  than R2 does. Two tests for these are in their own class, because the accepted evals count the
  tests of the first one.
- After Codex round 2: comparing the recorded path only as a file also accepted a file reached through
  a link that replaced a folder. The path is now compared as text too, apart from capitals. The
  README, the findings list and the intent say that a tab with unsaved edits wins.
- After Codex round 3 work stopped, because the exceptions of the rule kept producing gaps. James
  chose "Use the strict rule": the recorded path counts only if the resolved path is the same byte
  for byte. That replaces the exception for capitals from round 1, whose test now expects a skipped
  tab, and it limits the exception for device numbers.
- After Codex round 4 the rule stayed as it is. The recorded path is resolved before the file there
  is compared, so a link left where the file was is followed. `isSameFile` no longer takes two
  spellings of an accented letter for one file when a disk has a file for each; that case was not
  run, because it needs such a disk. The documents use one sentence for the device number.
- After Codex round 5: messages began to expire while the session was still being restored, before
  there was a window. They now wait for it.
- After Codex round 6: the promise about messages is narrower. James was asked, because showing
  every one of very many would need a queue, and chose the narrower promise ("Option 1").
