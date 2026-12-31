# Review findings: session-file-unreadable (PR 43)

Codex round 1 of 8, full review at `fe5b542`: FAIL, 104,980 tokens. The full text is on the PR
(comments 44439 and 44440). P2-1, P2-2 and P3-2 to P3-4 are answered in `46de4c7`, `4b5e89d` and
`b58ca20`. P3-1 is answered except that the tests do not wait for a pending delayed save.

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
