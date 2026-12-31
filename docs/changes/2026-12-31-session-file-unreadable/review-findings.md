# Review findings: session-file-unreadable (PR 43)

Codex round 1 of 8, full review at `fe5b542`: FAIL, 104,980 tokens. The full text is on the PR
(comments 44439 and 44440). P2-1, P2-2 and P3-2 to P3-4 are answered in `46de4c7`, `4b5e89d` and
`b58ca20`. P3-1 was answered in part; see round 2.

| ID | Grade | Finding | Suggested fix |
|---|---|---|---|
| P2-1 | P2, caused by this change | `draftEntries` in `AppState.swift` keeps a draft entry after a later clean backup deleted that draft. If Drafts then cannot be searched and a new draft cannot be written, the session names the old entry: after Save As from A to B, it can bring back A with a deleted draft. The code before the change kept B's entry without a draft | Drop cached entries when their draft is retired. Test with a clean backup in between; `FileFidelityTests.swift:1096-1112` must still pass |
| P2-2 | P2, narrow | `isAbsent` looks up the folder and the file separately. If the folder goes away in between, the file counts as absent | Open the folder once and use `fstatat` with `AT_SYMLINK_NOFOLLOW`, as `FileSaver.swift:363-375` does |
| P3-1 | P3 | The tests leave panel visibility, messages, draft records and folder modes changed | Restore them |
| P3-2 | P3 | The readable-session control does not show that the session was restored | Set a panel to the opposite first and check it |
| P3-3 | P3 | The draft test can pass without a second save | Check that the save committed, the message, and the draft's text |
| P3-4 | P3 | `intent.md` says the next backup replaces the session; it can, if access has returned | Say "can" |

Already on `main` and not part of the verdict. Both are in the findings list and APPS-113:
- P2 (P2-33): a draft that cannot be read when the session is restored loses its place in the session at the
  next backup. The draft file stays.
- P3: `DraftBackups.prune` forgets a draft it could not look at, so it is never cleaned up.

## Round 2 of 8

Full review at `ffb4ec1`: FAIL, 126,452 tokens. The full text is on the PR (comment 44451).

| ID | Grade | Finding | Answer |
|---|---|---|---|
| P2-1 | P2, caused by this change | A draft that a backup found missing stays remembered if that backup cannot save the session, and can be named by a later one | Fixed: the app forgets the draft when it finds it missing. `testADraftSeenToBeGoneIsNotNamedAgain` |
| P3-1 | P3 | The tests leave drafts, a failure state and a pending delayed save behind | The tests now end with a backup, which clears the first two. A pending delayed save is not cancelled, and drafts from before a test are not kept |
| P3-2 | P3 | The deleted-draft test changes the recent files | Put back after each test |
| P3-3 | P3 | The deleted-draft test could take the backup before for the last one | The test now stops if the session before has the same sidebar state |

## Round 3 of 8

Full review at `6be1026`: FAIL, 151,581 tokens. The full text is on the PR (comment 44465). It found
no remaining defect in the launch part (R1).

| ID | Grade | Finding | Answer |
|---|---|---|---|
| P2-1 | P2, caused by this change | A draft is forgotten before it is deleted. If the session cannot be saved and the deletion fails too, a draft that still exists is no longer named | Split out: P2-34 (APPS-114). `saveSession` goes back to how it was, which also takes back the answers to P2-1 of rounds 1 and 2 |
| P3-1 | P3 | The tests can change the active tab and Find in Selection | Put back after each test. A delayed save is still not cancelled |
| P3-2 | P3 | The red run leaves a draft in its scratch profile | Gone with the draft tests |
