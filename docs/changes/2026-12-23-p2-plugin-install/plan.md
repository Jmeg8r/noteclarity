---
change: 2026-12-23-p2-plugin-install
status: accepted
track: T2
intent: ./intent.md
linear: pending
---
# Plan: fix the two plugin P2 findings

## Files that change
- New: `NoteClarity/PluginSystem/BundledPluginSeeder.swift`,
  `NoteClarityTests/PluginInstallTests.swift`
- Changed: `PluginManager.swift`, `README.md`, `CLAUDE.md`

## Order of work
1. James accepts evals.md.
2. Red commit, subject starting `test(p2-plugins): red`: the plugin tests and seams from PR 28's
   red commit `4442ac8`, with today's behaviour.
3. One commit that brings the plugin code and tests to their state at PR 28 commit `db690ec`
   (`git checkout db690ec -- <the files above>`, and the plugin parts of README and CLAUDE.md).
4. Failing tests for Codex round 5 findings 7, 8 and 9, then the fix:
   - 7: read `id` from the manifest on its own and reserve it before full decoding.
   - 8 and 9: note a failed record write in preferences; until a run records again, a missing
     copy counts as deleted and a differing copy as edited.
5. Full suite, PR, Codex review, merge.

## Risks
- The seeder runs at every launch. The tests cover first run, delete, update, edited copy,
  record failure, and the real bundled plugins.
- PR 28 must drop the same files. Whichever merges second merges `main` in first; the two do
  not share a file except README.md, in different sections.

## Agent pattern
none

## Proof
evals.md.

## Review count
This code was reviewed in PR 28 rounds 1 to 5 (all FAIL), so the count carries over: the next
Codex review of this PR is round 6 of 8. Tokens so far: 146,093, 176,111, 178,824 (plus a
stopped run of 140,168), 160,296, 175,341.

## Open findings carried over (Codex round 5, PR 28)
- 7: a valid plugin ID is released when another manifest field fails decoding.
- 8: a disabled plugin with no stored on or off flag can return enabled with new permissions
  after a failed record write.
- 9: after a failed first record write, a user's rollback to an older released copy can be
  overwritten.

## Deviations
- Findings 8 and 9 are closed by a failure note kept in preferences, not by refusing to act in
  the failing run: that run already installs nothing, and the harm came in the run after it.
- `PluginInstance.swift` is not touched: its one changed line in PR 28 belongs to the editor work.
- Codex round 6 (the first on this PR) failed with 6 P2s and no P1. All six are fixed: IDs are
  also read from damaged text and remembered per folder; a copy under another folder name blocks
  automatic approval; the failure note names plugins, lives in the profile's preferences and is
  cleared only by a complete recorded run; a stale record authorises nothing after a failure;
  runs take turns through a lock file; a copy changed during an update is recorded as edited.
- Codex round 7 failed with 8 P2s and no P1, most in the recovery code added for rounds 5 and 6.
  James narrowed the scope (see spec, "What is promised, and what is not"). Fixed inside it: an
  unreadable manifest keeps its remembered ID, a folder that cannot be locked leaves a failure
  note, a damaged record is not rebuilt without a plugin it could not check, and a stale record
  stays distrusted when the copy was away during recovery. Dropped: picking an ID out of
  non-JSON text, which could pick a command's ID. Outside it: two copies of the app at once,
  and copies under other folder names after a failed record.
