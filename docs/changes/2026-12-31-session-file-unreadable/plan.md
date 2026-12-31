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
  - New `isAbsent`: the folder can be opened, and a lookup inside it confirms that nothing in it
    has the name.
  - `restoreSession` uses it instead of `fileExists` (R1). It also ends an earlier pause first, so
    each restore decides for itself. The app restores once per launch; this matters for the tests.
- `NoteClarityTests/SessionFileTests.swift`: new, six tests.
- `README.md`: the recovery paragraph names the case.
- `docs/reviews/2026-12-22-adversarial-review.md`: mark P2-31, record P2-33 and P2-34.

## Order of work
1. The tests, as their own commit. → verify: `check-red.sh` (three fail on behaviour, two controls pass)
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
- P2: all new tests pass.
- P3: the full suite passes and is not smaller.
- P4: the findings list and the README say what the app does.
- P5: Codex passes the full pull request.
- P6: saving the session, drafts included, is the same code as before.

## Options not taken
- **Resume backups when the file can be read again.** The tabs of the earlier session would have to
  be merged with those opened since. That is a feature, not a fix.
- **Share one helper with the plugin code.** `BundledPluginSeeder.isAbsent` looks at the name only,
  and its callers handle an unreachable folder themselves.

## Deviations
From Codex round 1 on PR 43:
- **The folder and the file were looked up one after the other.** If the folder went away in
  between, the file counted as absent. `isAbsent` now opens the folder and looks inside it. No
  test covers that moment; the tests cover the folder's states before and after it.
- The tests put back what they change in the shared app: folder mode, panels, messages, active tab and
  Find state. A delayed save they cause is not cancelled.

From Codex rounds 1 to 3 on PR 43:
- **Drafts are split out.** The plan also used `isAbsent` for the last good draft (R2). Each round
  found another case where a remembered draft was kept too long or forgotten too early. James chose
  to split it out. `saveSession` is as it was; the work is P2-34 (APPS-114).
