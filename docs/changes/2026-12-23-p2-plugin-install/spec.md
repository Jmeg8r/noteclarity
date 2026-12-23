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
- **IDs**: every installed folder whose `manifest.json` has a readable `id` reserves that ID,
  whether or not the manifest decodes or validates. Only IDs reserved once, ignoring case, load.
- **Bundled plugins** (`BundledPluginSeeder`): a record file inside the Plugins folder holds a
  digest of every file in each installed copy. Copies from before the record existed are matched
  against the digests of the versions that were on `main`. An update moves the old copy aside,
  checks it again, and puts it back if it was edited meanwhile. The record is written before
  anything is installed, and approval moves only to code matching the app's own copy. If the
  record is damaged, missing plugins are assumed deleted.
- **When the record cannot be written**: the app says so and changes nothing it cannot record.
  It installs no bundled plugin over an existing copy, enables nothing and grants nothing in
  that run, so a later run never has to guess what an unrecorded copy was.

## Known limits
- While a bundled plugin is updated, an editor writing one of its files through an already open
  handle can lose that write.
- If the install record cannot be written, a bundled plugin deleted before it can be written may
  return. It returns switched off, with no permission.
- If the app is stopped between recording and installing a bundled plugin, that plugin counts as
  deleted; if stopped right after an update, the plugin asks for approval again.
- A bundled plugin deleted before this version returns once more; after that, deletion holds.
- If a plugin is removed and another with the same ID, or a case variant, is approved later, the
  new one finds the old stored data.
