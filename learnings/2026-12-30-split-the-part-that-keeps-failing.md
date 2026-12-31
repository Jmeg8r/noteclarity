# Split off the part that keeps failing review

**Date:** 2026-12-30 · **Project:** NoteClarity (PR 36, APPS-92)

## Problem
One change answered three saving findings: P2-10 (Save in a close or quit question recreates a
file that was moved away), P2-11 (a tab reopens as another file after its link was redirected)
and P2-12 (a tag added during a question is not noticed). Codex failed it three times.

## Approach that worked
1. **Sort the findings by the part they come from.** Three of the four P2s in round 3 were about
   the rule for reopening tabs (P2-11). The fourth was about Copy Path and Reveal in Finder,
   which had been changed for the same finding.
2. **Stop and offer two ways out:** simplify that rule, or split it off. James chose the split.
3. **Take it out completely.** `restoreSession`, `reportedPath`, `TabBarView.swift` and the
   README went back to exactly what `main` had, so a reviewer can compare them instead of
   reasoning about them. Round 4 reviewed the smaller change in full and passed it.
4. **Test a finding before writing code for it.** For P2-12 a test on the old code showed that
   the tag and the access rule are both still there after the save. The wrong part was a
   sentence in an older spec, so that was corrected and no code was added.

## The design of the P2-10 fix
Permission to recreate a missing file is worked out before the first question, not when the
answer comes. While a question is open the app can mark a tab as missing its file, but that mark
is behind the question, so the user has not been told.

## What to watch for
- **A split leaves a git trap.** The branch history holds the removed commits and a commit that
  undoes them. After the merge, git counts `fix/session-reopen-p2-11` as merged, so merging it
  again brings nothing back. The work has to be re-applied on a new branch.
- **The evals change with the split.** They named P2-11, so they were reopened as a draft in
  their own commit and accepted again before the code commit.
- **A fallback deserves the same suspicion as the main rule.** "Otherwise take the file now at
  the old path" was the step behind two of the round 3 findings.

## What is still open
P2-28 (APPS-105) in `docs/reviews/2026-12-22-adversarial-review.md`. P2-11 (APPS-104) was fixed later
by PR 38, with a new rule instead of the saved branch, which is deleted. See
`2026-12-30-one-strict-condition-beats-exceptions.md`.
