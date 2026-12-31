---
change: 2026-12-31-plugin-install-fail-closed
status: accepted
track: T1
author: james
accepted_by: claude
linear: APPS-91
source: conversation
build: done
risk: medium
risk_reason: "Decides which plugin code is installed, switched on and approved, and which plugin may reach stored data."
touches:
  - NoteClarity/PluginSystem/BundledPluginSeeder.swift
  - NoteClarity/PluginSystem/PluginManager.swift
  - NoteClarityTests/PluginInstallTests.swift
  - README.md
  - docs/reviews/2026-12-22-adversarial-review.md
  - docs/changes/2026-12-31-plugin-install-fail-closed/
---
# Intent: what cannot be checked is not taken as absent

Source: findings P2-13 to P2-17 in `docs/reviews/2026-12-22-adversarial-review.md` (James,
2026-12-31: "Let's go with APPS-91"). Follows `docs/changes/2026-12-23-p2-plugin-install`.

## Problem
Reproduced with tests on `main` at `0fa9f23`:
- **P2-13** When the Plugins folder cannot be searched, the note about the failed run names no
  plugin. A bundled plugin deleted afterwards, with no install record, returns switched on. The
  same happens when a plugin's copy is a link into a folder that cannot be searched.
- **P2-14** A plugin folder that cannot be searched loses its remembered ID, so a plugin whose ID
  differs only in letter case is accepted and can reach the first one's stored data. The same
  happens when the plugin is a link and its target is away.
- **P2-15** A manifest that does not decode and holds a number too large to read gives up no ID,
  with the same result.
- **P2-16** When a bundled plugin is installed again, an approval the user gave to an edited copy
  is moved to the app's code.
- **P2-17** The README tells the user to remove edited copies to get the originals back. After a
  run that could not record, the first try brings nothing back, and the edited copy is gone.

## Proposed outcome
- **R1** A bundled plugin counts as having no copy only if the system says that nothing has that
  name in the Plugins folder.
- **R2** A folder that was scanned before gives up its ID only if it is gone from the Plugins
  folder, is a plain file, could be looked into and has no `plugin.json`, or names another
  usable ID.
- **R3** An ID that can be read from a manifest is used, whatever the other fields hold.
- **R4** Installing a bundled plugin whose on/off choice is saved approves nothing and switches
  nothing on.
  If its approval was for other code, the check at loading switches it off, as it does for any
  plugin whose code changed, and enabling it asks for approval.
- **R5** The README says to move edited copies out of the folder instead of removing them, and
  what to do if an original does not come back at the first try.

## Not in this change
- What the spec of `2026-12-23-p2-plugin-install` lists as not promised.
- A bundled plugin that was here before but has no saved on/off choice, for example because it was
  installed beside another copy and never switched on. It counts as a first install, as before.
- Approvals from before the app recorded the code they were for. They are bound to the code that
  is there when the plugin is next loaded or enabled, as before.
- A `plugin.json` that is not JSON, or cannot be read, in a folder that was never scanned before.
