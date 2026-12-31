---
change: 2026-12-31-session-file-unreadable
status: accepted
track: T1
intent: ./intent.md
linear: APPS-110
---
# Plan: a session that cannot be looked at is not replaced

## Files that change
- `NoteClarity/App/AppState.swift`
  - New `isAbsent`: the folder can be reached, and `FileStamp.of` confirms that nothing in it has
    the name.
  - `restoreSession` uses it instead of `fileExists` (R1). It also ends an earlier pause first, so
    each restore decides for itself. The app restores once per launch; this matters for the tests.
  - `saveSession` uses it for the last good draft (R2).
- `NoteClarityTests/SessionFileTests.swift`: new, seven tests.
- `README.md`: the recovery paragraph names the case.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-31.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (four fail on behaviour, two controls pass)
2. The fix. → verify: the class, then the full suite
3. The documents. → verify: the text check in evals.md
4. Pull request, forge gate, Codex.

## Risks
- While backups are paused, unsaved edits of that run are not backed up. Quitting still asks about
  them. This is how an unreadable session file is treated today.
- If the app's folder cannot be created or reached on a first run, the message speaks of a previous
  session although there may be none. Before, the first failed backup gave a different message.
- A `session.json` that is a link leading nowhere pauses backups at every launch until the link is
  repaired or removed. Before, the link was replaced by a new session.

## Agent pattern
none

## Proof
- P1: the tests that describe the finding fail on the code before the change, on behaviour.
- P2: all seven new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.

## Options not taken
- **Resume backups when the file can be read again.** The tabs of the earlier session would have to
  be merged with those opened since. That is a feature, not a fix.
- **Share one helper with the plugin code.** `BundledPluginSeeder.isAbsent` looks at the name only,
  and its callers handle an unreachable folder themselves.

## Deviations
None yet.
