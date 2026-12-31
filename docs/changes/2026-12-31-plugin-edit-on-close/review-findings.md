# Review findings: plugin-edit-on-close (PR 45)

## Round 1 of 8

Full review at `d3cf820`: FAIL, 151,794 tokens. The full text is on the PR (comment 44518).

| ID | Grade | Finding | Answer |
|---|---|---|---|
| P2-1 | P2, caused by this change | The message blames a plugin when the saved file has gone away | Fixed: that case has its own message, and the other one names no cause |
| P2-2 | P2, caused by this change | After the last window has closed, the message cannot be seen | Promise narrowed in `intent.md` and the README, as James ruled for two earlier messages |
| P3-1 | P3 | Loading the test plugin also installs the bundled ones in the scratch profile | The tests use their own plugin folder and do not load the bundled plugins |
| P3-2 | P3 | The tests leave recent files, Find state and a session behind | Put back, and the session is written again at the end. A pending delayed save is not cancelled |
| P3-3 | P3 | The Close Others test does not check the kept tab | It checks who was asked and that the kept tab is untouched |
| P3-4 | P3 | The controls do not show that the plugin heard the save | The two controls that save count the event. The second close is skipped if the first one closed the tab |

Already on `main` and not part of the verdict: P2-35 (APPS-115), P2-36 (APPS-116) and P2-37 (APPS-117)
in the findings list.

## Round 2 of 8

Full review at `143b888`: FAIL, 166,905 tokens. The full text is on the PR (comment 44528). It confirmed
that the lost edit itself is fixed.

| ID | Grade | Finding | Answer |
|---|---|---|---|
| P2-1 | P2, caused by this change | "No longer there" and "was changed again" claim more than the app knows | The messages say that the file cannot be found, or that the document counts as unsaved again |
| P2-2 | P2, caused by this change | `plan.md` said that the tests put back the preferences, but two were left out | All four are saved before each test and put back after it |
| P3-1 | P3 | The Close Others test can close unrelated tabs | The app's own tabs are set aside during each test |
| P3-2 | P3 | The kept tab could have been closed unnoticed | The open tabs are checked |
| P3-3 | P3 | Two tests did not check the saved event | They count it |
| P3-4 | P3 | The missing-file test did not check that the text still counts as unsaved | It does |

Already on `main` and not part of the verdict: P2-38 (APPS-118) in the findings list.
