---
change: 2026-12-23-p2-plugin-install
status: accepted
track: T2
intent: ./intent.md
accepted_by: claude
linear: pending
skills_in_force: []
chatprd_review_status: not-run:repo not in chatprd-repos.json
chatprd_review_attempts: 0
---
# Spec: fix the two plugin P2 findings

R1 and R2 here are R4 and R5 of `2026-12-23-p2-data-integrity`, where five Codex rounds reviewed
this code.

## Requirements
- **R1 (P2-04)** Plugins whose IDs match when letter case is ignored are all refused, as exact
  duplicates already are. An installed plugin whose manifest names an ID keeps that ID reserved
  even when the rest of the manifest cannot be read.
- **R2 (P2-05)** A deleted bundled plugin stays deleted. An unmodified copy is updated and keeps
  its enabled or disabled state. An edited copy is never overwritten, and the user is told once
  per bundled version. An update gains no permission the user had not already granted. A bundled
  plugin is switched on and granted its permissions without asking only on a first install into
  a Plugins folder that held no copy of it.

## Design
- **IDs**: every installed folder with a `plugin.json` reserves the ID that file names, whether
  or not the manifest decodes or validates. The ID is read as JSON, or picked out of the text if
  the file is not JSON, or taken from what that folder was last seen with (kept in preferences).
  Only IDs reserved once, ignoring case, load.
- **First install**: a bundled plugin is switched on and granted only if no other folder in the
  Plugins folder names its ID. Otherwise it is installed and left for the user to approve.
- **Bundled plugins** (`BundledPluginSeeder`): a record file inside the Plugins folder holds a
  digest of every file in each installed copy. Copies from before the record existed are matched
  against the digests of the versions that were on `main`. An update moves the old copy aside,
  checks it again, and puts it back if it was edited meanwhile. The record is written before
  anything is installed, and approval moves only to code matching the app's own copy. If the
  record is damaged, missing plugins are assumed deleted.
- **One run at a time**: a run holds a lock file in the Plugins folder, so a second copy of the
  app waits and then decides from what the first left.
- **When the record cannot be written**: the app says so and keeps a note in the profile's
  preferences, outside the Plugins folder, naming the bundled plugins that had a copy in the
  folder at the time. The note is removed only by a run that checked every bundled plugin and
  has its decisions on record. While it stands, no record and no match with an earlier release
  counts as proof that a copy is the app's own: a copy that differs from the app's is kept as
  edited, a named plugin that is missing is assumed deleted, and a plugin that had no copy may
  still be installed. A copy found changed in the middle of an update is recorded as edited.

## Known limits
- While a bundled plugin is updated, an editor writing one of its files through an already open
  handle can lose that write.
- If neither the install record nor the profile's preferences can be kept (both unwritable, or
  the preferences removed afterwards), nothing says that a run failed. A bundled plugin deleted
  after such a run can return as a first install, and a copy rolled back to an earlier release
  can be updated. The same goes for a folder's remembered ID.
- After a failed record, copies that differ from the app's are kept even if untouched, so they
  miss that update. Removing such a copy and the record file reinstalls the current version.
- A `plugin.json` with no readable `id` in a folder never scanned before reserves nothing.
- If the app is stopped between recording and installing a bundled plugin, that plugin counts as
  deleted; if stopped right after an update, the plugin asks for approval again.
- A bundled plugin deleted before this version returns once more; after that, deletion holds.
- If a plugin is removed and another with the same ID, or a case variant, is approved later, the
  new one finds the old stored data.
