import CryptoKit
import XCTest
@testable import NoteClarity

/// Which plugin folders are installed, updated, left alone or refused.
final class PluginInstallTests: XCTestCase {
    private var root: URL!
    private var source: URL!
    private var installed: URL!
    private var manager: PluginManager!
    private var originalPluginsDirectory: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("nc-install-\(UUID().uuidString)")
        source = root.appendingPathComponent("bundle")
        installed = root.appendingPathComponent("plugins")
        for folder in [source!, installed!] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        manager = PluginManager()
        originalPluginsDirectory = PluginManager.pluginsDirectory
        PluginManager.pluginsDirectory = installed
    }

    override func tearDownWithError() throws {
        PluginManager.pluginsDirectory = originalPluginsDirectory
        try FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func plugin(_ id: String, in parent: URL, folder: String? = nil, panel: String = "v1",
                        permissions: [String] = ["storage"]) throws -> URL {
        let directory = parent.appendingPathComponent(folder ?? id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest: [String: Any] = ["id": id, "name": id, "version": "1", "apiVersion": "1.0",
                                       "main": "main.js", "permissions": permissions]
        try JSONSerialization.data(withJSONObject: manifest, options: .sortedKeys)
            .write(to: directory.appendingPathComponent("plugin.json"))
        try Data("// main".utf8).write(to: directory.appendingPathComponent("main.js"))
        try Data(panel.utf8).write(to: directory.appendingPathComponent("panel.html"))
        return directory
    }

    /// Held here, not in preferences, so one test's failed record is not another's.
    private var unrecorded: [String]?

    private func seeder(earlier: [String: Set<String>] = [:]) -> BundledPluginSeeder {
        var seeder = BundledPluginSeeder(source: source, destination: installed, earlierReleases: earlier)
        seeder.unrecorded = .init(get: { [unowned self] in unrecorded }, set: { [unowned self] in unrecorded = $0 })
        return seeder
    }

    private func seed(earlier: [String: Set<String>] = [:]) -> [BundledPluginSeeder.Change] {
        let changes = seeder(earlier: earlier).run()
        manager.applySeedChanges(changes)
        manager.scan()
        return changes
    }

    private func panel(_ id: String) throws -> String {
        try String(contentsOf: installed.appendingPathComponent(id).appendingPathComponent("panel.html"), encoding: .utf8)
    }

    private func uniqueID() -> String { "nc.test.\(UUID().uuidString.lowercased())" }

    // MARK: P2-04

    func testIDsDifferingOnlyByCaseAreBothRefused() throws {
        try plugin("probe.case", in: installed, folder: "one")
        try plugin("Probe.Case", in: installed, folder: "two")
        try plugin("probe.other", in: installed, folder: "three")
        manager.scan()
        let accepted = manager.records.filter { $0.validated != nil }.map(\.manifest.id)
        XCTAssertEqual(accepted, ["probe.other"])
        XCTAssertEqual(manager.records.count, 3)
    }

    /// A broken plugin still owns its ID, and its stored data.
    func testABrokenPluginStillReservesItsID() throws {
        let broken = try plugin("example.notes", in: installed, folder: "one")
        try FileManager.default.removeItem(at: broken.appendingPathComponent("main.js"))
        try plugin("Example.Notes", in: installed, folder: "two")
        manager.scan()
        XCTAssertEqual(manager.records.count, 2)
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 0)
    }

    /// Codex round 5, finding 7: the ID is readable though the manifest is not.
    func testAnIDStaysReservedWhenItsManifestDoesNotDecode() throws {
        let broken = try plugin("example.notes", in: installed, folder: "one")
        let manifest: [String: Any] = ["id": "Example.Notes", "name": "Notes", "version": 2,
                                       "apiVersion": "1.0", "main": "main.js"]
        try JSONSerialization.data(withJSONObject: manifest).write(to: broken.appendingPathComponent("plugin.json"))
        try plugin("example.notes", in: installed, folder: "two")
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 0)
        XCTAssertEqual(manager.records.first?.loadError?.contains("Duplicate plugin ID"), true)
    }

    /// Codex round 6, finding 1: the ID is in the file though the file is not JSON.
    func testAnIDStaysReservedWhenItsManifestIsNotEvenJSON() throws {
        let broken = try plugin("example.notes", in: installed, folder: "one")
        try Data(#"{"id":"Example.Notes","name":"Notes","version":}"#.utf8)
            .write(to: broken.appendingPathComponent("plugin.json"))
        try plugin("example.notes", in: installed, folder: "two")
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 0)
    }

    /// Codex round 6, finding 1: nothing of the ID is left, but the folder had one.
    func testAFolderKeepsTheIDItHadWhenItsManifestIsDestroyed() throws {
        let id = uniqueID()
        let broken = try plugin(id, in: installed, folder: "one")
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 1)
        try Data("{".utf8).write(to: broken.appendingPathComponent("plugin.json"))
        try plugin(id.uppercased(), in: installed, folder: "two")
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 0)
    }

    /// Codex round 7, finding 2: the file is there but cannot be read.
    func testAFolderKeepsItsIDWhenItsManifestCannotBeRead() throws {
        let id = uniqueID()
        let locked = try plugin(id, in: installed, folder: "one").appendingPathComponent("plugin.json")
        manager.scan()
        XCTAssertEqual(chmod(locked.path, 0), 0)
        defer { chmod(locked.path, 0o644) }
        try plugin(id.uppercased(), in: installed, folder: "two")
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 0)
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 0, "and it is still remembered")
    }

    // MARK: P2-05

    func testFirstRunInstallsAndEnables() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        XCTAssertEqual(seed().map(\.action), [.installed])
        XCTAssertEqual(manager.records.first?.enabled, true)
        XCTAssertEqual(manager.grantStore.grant(for: id)?.permissions, ["storage"])
    }

    func testADeletedBundledPluginStaysDeleted() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        _ = seed()
        try FileManager.default.removeItem(at: installed.appendingPathComponent(id))
        XCTAssertEqual(seed(), [])
        XCTAssertEqual(manager.records.count, 0)
    }

    func testEmptyingThePluginsFolderReinstallsEverything() throws {
        try plugin(uniqueID(), in: source)
        _ = seed()
        try FileManager.default.removeItem(at: installed)
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        XCTAssertEqual(seed().map(\.action), [.installed])
    }

    func testAnUnmodifiedCopyIsUpdatedAndKeepsItsDisabledState() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        manager.setEnabled(try XCTUnwrap(manager.records.first).id, false)
        try plugin(id, in: source, panel: "v2")
        XCTAssertEqual(seed().count, 1)
        XCTAssertEqual(try panel(id), "v2")
        XCTAssertEqual(manager.records.first?.enabled, false)
    }

    func testACopyTheUserEditedIsNeverOverwritten() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: installed, panel: "mine")
        try plugin(id, in: source, panel: "v2")
        XCTAssertEqual(seed().map(\.action), [.keptModified])
        XCTAssertEqual(try panel(id), "mine")
        XCTAssertEqual(seed(), [], "the notice appears once per app version")
    }

    func testAnUntouchedCopyFromBeforeTheRecordIsUpdated() throws {
        let id = uniqueID()
        let old = try plugin(id, in: installed, panel: "v1")
        try plugin(id, in: source, panel: "v2")
        let known = [id: Set([try legacyDigest(old)])]
        XCTAssertEqual(seed(earlier: known).count, 1)
        XCTAssertEqual(try panel(id), "v2")
    }

    /// Computed here, not by the seeder, so a change to its digest format
    /// (which would orphan the hard-coded release digests) fails this test.
    private func legacyDigest(_ directory: URL) throws -> String {
        var input = Data()
        for name in ["main.js", "panel.html", "plugin.json"] {
            input += Data(name.utf8) + [0]
            input += Data(SHA256.hash(data: try Data(contentsOf: directory.appendingPathComponent(name))))
        }
        return SHA256.hash(data: input).map { String(format: "%02x", $0) }.joined()
    }

    func testAnEditThatMatchesAnOldReleaseIsStillTheUsersEdit() throws {
        let id = uniqueID()
        let old = try plugin(id, in: root, folder: "old", panel: "v1")
        try plugin(id, in: source, panel: "v2")
        let known = [id: Set([try legacyDigest(old)])]
        _ = seed(earlier: known)
        try plugin(id, in: installed, panel: "v1")
        _ = seed(earlier: known)
        XCTAssertEqual(try panel(id), "v1")
    }

    func testADamagedRecordDoesNotBringADeletedPluginBack() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        _ = seed()
        try FileManager.default.removeItem(at: installed.appendingPathComponent(id))
        try Data("not json".utf8).write(to: installed.appendingPathComponent(BundledPluginSeeder.recordName))
        for _ in 0..<2 { XCTAssertEqual(seed(), []) }
        XCTAssertEqual(manager.records.count, 0)
    }

    func testADamagedRecordDoesNotOverwriteARestoredOldRelease() throws {
        let id = uniqueID()
        let old = try plugin(id, in: root, folder: "old", panel: "v1")
        try plugin(id, in: source, panel: "v2")
        let known = [id: Set([try legacyDigest(old)])]
        _ = seed(earlier: known)
        try plugin(id, in: installed, panel: "v1")
        try Data("not json".utf8).write(to: installed.appendingPathComponent(BundledPluginSeeder.recordName))
        for _ in 0..<2 {
            _ = seed(earlier: known)
            XCTAssertEqual(try panel(id), "v1")
        }
    }

    func testAnEditMadeDuringTheUpdateSurvives() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2")
        var seeder = seeder()
        seeder.beforeReplacing = { try? Data("late edit".utf8).write(to: $0.appendingPathComponent("panel.html")) }
        XCTAssertEqual(seeder.run().map(\.action), [.keptModified])
        XCTAssertEqual(try panel(id), "late edit")
    }

    func testAPluginThatCouldNotBeReadAtFirstStaysDeletedLater() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v2")
        let copy = try plugin(id, in: installed, panel: "v1")
        let unreadable = copy.appendingPathComponent("panel.html").path
        XCTAssertEqual(chmod(unreadable, 0), 0)
        XCTAssertEqual(seed(), [])
        XCTAssertEqual(chmod(unreadable, 0o644), 0)
        try FileManager.default.removeItem(at: copy)
        XCTAssertEqual(seed(), [])
        XCTAssertEqual(manager.records.count, 0)
    }

    func testCodeEditedRightAfterAnUpdateDoesNotInheritTheApproval() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        let approved = try XCTUnwrap(manager.grantStore.grant(for: id))
        try Data("// main v2".utf8).write(to: source.appendingPathComponent("\(id)/main.js"))
        let changes = seeder().run()
        let script = installed.appendingPathComponent("\(id)/main.js")
        try Data("// not what the app installed".utf8).write(to: script)
        manager.applySeedChanges(changes)
        XCTAssertEqual(manager.grantStore.grant(for: id), approved)
    }

    func testAnUntouchedUpdateDoesInheritTheApproval() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        let approved = try XCTUnwrap(manager.grantStore.grant(for: id))
        try Data("// main v2".utf8).write(to: source.appendingPathComponent("\(id)/main.js"))
        _ = seed()
        let directory = installed.appendingPathComponent(id)
        let now = try XCTUnwrap(manager.grantStore.grant(for: id))
        XCTAssertNotEqual(now.identity, approved.identity)
        XCTAssertEqual(now.identity, PluginIdentity.digest(directory: directory, mainURL: directory.appendingPathComponent("main.js")))
    }

    func testNothingIsInstalledThatCannotBeRecorded() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        var problems: [String] = []
        var seeder = seeder()
        seeder.saveRecord = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        seeder.onProblem = { problems.append($0) }
        XCTAssertEqual(seeder.run(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.appendingPathComponent(id).path))
        XCTAssertFalse(problems.isEmpty)
        XCTAssertEqual(seed().map(\.action), [.installed], "it installs once recording works again")
    }

    func testAnOldCopyThatCannotBeDeletedDoesNotUndoTheUpdate() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        let old = installed.appendingPathComponent("\(id)/panel.html")
        let handle = try FileHandle(forReadingFrom: old)
        XCTAssertEqual(chflags(old.path, UInt32(UF_IMMUTABLE)), 0)
        defer { fchflags(handle.fileDescriptor, 0); try? handle.close() }
        try plugin(id, in: source, panel: "v2")
        let changes = seed()
        XCTAssertEqual(changes.count, 1)
        XCTAssertNotEqual(changes.first?.action, .keptModified)
        XCTAssertEqual(try panel(id), "v2")
    }

    func testARollbackSurvivesAnUpdateThatCouldNotBeRecorded() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2")
        var seeder = seeder()
        var isReplacing = false
        seeder.beforeReplacing = { _ in isReplacing = true }
        seeder.saveRecord = {
            if isReplacing { throw CocoaError(.fileWriteNoPermission) }
            try $0.write(to: $1, options: .atomic)
        }
        _ = seeder.run()
        XCTAssertEqual(try panel(id), "v2")
        try plugin(id, in: installed, panel: "v1")
        _ = seed()
        XCTAssertEqual(try panel(id), "v1")
    }

    /// With no record possible, a deleted plugin may return, but never with more
    /// than the user had last allowed.
    func testAPluginThatReturnsUnrecordedKeepsItsLastState() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        _ = seed()
        manager.setEnabled(try XCTUnwrap(manager.records.first).id, false)
        try FileManager.default.removeItem(at: installed.appendingPathComponent(id))
        try FileManager.default.removeItem(at: installed.appendingPathComponent(BundledPluginSeeder.recordName))
        try plugin(id, in: source, permissions: ["storage", "network"])
        _ = seed()
        XCTAssertEqual(manager.records.first?.enabled, false)
        XCTAssertEqual(manager.grantStore.grant(for: id)?.permissions, ["storage"])
    }

    /// Codex round 6, finding 2.
    func testACopyUnderAnotherFolderNameBlocksAutomaticApproval() throws {
        let id = uniqueID()
        try plugin(id, in: installed, folder: "backup")
        try plugin(id, in: source, permissions: ["storage", "network"])
        XCTAssertEqual(seed().map(\.action), [.installed])
        XCTAssertNil(manager.grantStore.grant(for: id))
        try FileManager.default.removeItem(at: installed.appendingPathComponent("backup"))
        manager.scan()
        XCTAssertEqual(manager.records.first?.enabled, false)
        XCTAssertEqual(manager.records.first?.granted, [])
    }

    /// Codex round 6, finding 3: a later run with nothing to write must not forget the failure.
    func testAFailedInstallIsNotForgottenByTheRunThatFailed() throws {
        let id = uniqueID()
        let old = try plugin(id, in: root.appendingPathComponent("old"), panel: "v1")
        let known = [id: Set([try BundledPluginSeeder.digest(of: old)])]
        try plugin(id, in: source, panel: "v2")
        runWithoutBeingAbleToRecord()
        XCTAssertNotNil(unrecorded)
        try plugin(id, in: installed, panel: "v1")
        XCTAssertEqual(seed(earlier: known).map(\.action), [.keptModified])
        XCTAssertEqual(try panel(id), "v1")
        _ = seed(earlier: known)
        XCTAssertEqual(try panel(id), "v1", "and the run after that leaves it too")
    }

    /// Codex round 6, finding 4: the record still names the version the user went back to.
    func testAStaleRecordDoesNotAuthoriseAnOverwriteAfterAFailure() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2")
        try plugin(id, in: installed, panel: "v2")
        runWithoutBeingAbleToRecord()
        try plugin(id, in: installed, panel: "v1")
        _ = seed()
        XCTAssertEqual(try panel(id), "v1")
        _ = seed()
        XCTAssertEqual(try panel(id), "v1", "and the run after that leaves it too")
    }

    /// Codex round 7, finding 3: a folder that cannot be locked cannot be recorded either.
    func testARunThatCannotLockTheFolderLeavesANote() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        try plugin(id, in: installed)
        XCTAssertEqual(chmod(installed.path, 0o555), 0)
        defer { chmod(installed.path, 0o755) }
        XCTAssertEqual(seeder().run(), [])
        XCTAssertEqual(unrecorded, [id])
    }

    /// Codex round 7, finding 5: the record is damaged and this plugin could not be checked.
    func testADeletedPluginStaysDeletedWhenADamagedRecordIsRebuiltWithoutIt() throws {
        let id = uniqueID()
        let script = try plugin(id, in: source).appendingPathComponent("main.js")
        _ = seed()
        try FileManager.default.removeItem(at: installed.appendingPathComponent(id))
        try Data("{".utf8).write(to: installed.appendingPathComponent(BundledPluginSeeder.recordName))
        XCTAssertEqual(chmod(script.path, 0), 0)
        _ = seed()
        XCTAssertEqual(chmod(script.path, 0o644), 0)
        XCTAssertEqual(seed(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.appendingPathComponent(id).path))
    }

    /// Codex round 7, finding 6: the copy was away during the run that cleared the note.
    func testAStaleRecordStaysDistrustedWhenTheCopyWasAwayDuringRecovery() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2")
        try plugin(id, in: installed, panel: "v2")
        runWithoutBeingAbleToRecord()
        try FileManager.default.removeItem(at: installed.appendingPathComponent(id))
        _ = seed()
        XCTAssertNil(unrecorded)
        try plugin(id, in: installed, panel: "v1")
        _ = seed()
        XCTAssertEqual(try panel(id), "v1")
    }

    /// Codex round 6, finding 5.
    func testTheFailureNoteIsKeptInTheProfilesPreferences() throws {
        let note = BundledPluginSeeder.FailureNote.inPreferences
        let key = BundledPluginSeeder.FailureNote.preferencesKey
        defer { AppProfile.defaults.removeObject(forKey: key) }
        note.set(["one"])
        XCTAssertEqual(AppProfile.defaults.stringArray(forKey: key), ["one"])
        AppProfile.defaults.set(["two"], forKey: key)
        XCTAssertEqual(note.get(), ["two"])
        note.set(nil)
        XCTAssertNil(AppProfile.defaults.object(forKey: key))
    }

    /// Codex round 6, finding 6.
    func testASecondRunWaitsForTheOneInProgress() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2")
        let lock = open(installed.appendingPathComponent(BundledPluginSeeder.lockName).path, O_CREAT | O_RDWR, 0o644)
        XCTAssertGreaterThanOrEqual(lock, 0)
        defer { close(lock) }
        XCTAssertEqual(flock(lock, LOCK_EX), 0)
        let second = seeder()
        let finished = expectation(description: "the second run finished")
        DispatchQueue.global().async {
            _ = second.run()
            finished.fulfill()
        }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(try panel(id), "v1", "it must not start while the first holds the folder")
        XCTAssertEqual(flock(lock, LOCK_UN), 0)
        wait(for: [finished], timeout: 10)
        XCTAssertEqual(try panel(id), "v2")
    }

    /// Codex round 6, finding 6: what was there when the update gave way is not ours.
    func testACopyEditedDuringAnUpdateIsNoLongerCountedAsOurs() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2")
        var racing = seeder()
        racing.beforeReplacing = { _ in try? self.plugin(id, in: self.installed, panel: "mine") }
        XCTAssertEqual(racing.run().map(\.action), [.keptModified])
        try plugin(id, in: installed, panel: "v1")
        _ = seed()
        XCTAssertEqual(try panel(id), "v1")
    }

    private func runWithoutBeingAbleToRecord() {
        var failing = seeder()
        failing.saveRecord = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        manager.applySeedChanges(failing.run())
        manager.scan()
    }

    /// Codex round 5, finding 8: the copy was there, switched off, with nothing stored about it.
    func testARecordFailureEnablesAndGrantsNothing() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        try plugin(id, in: installed)
        runWithoutBeingAbleToRecord()
        XCTAssertEqual(manager.records.first?.enabled, false)
        try FileManager.default.removeItem(at: installed.appendingPathComponent(id))
        try plugin(id, in: source, permissions: ["storage", "network"])
        XCTAssertEqual(seed(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.appendingPathComponent(id).path))
        XCTAssertNil(manager.grantStore.grant(for: id))
        XCTAssertEqual(seed(), [], "and it stays away once the record can be written")
    }

    /// Codex round 5, finding 9: the user put an older release back after the failure.
    func testARecordFailureOverwritesNoExistingCopy() throws {
        let id = uniqueID()
        let old = try plugin(id, in: root.appendingPathComponent("old"), panel: "v1")
        let known = [id: Set([try BundledPluginSeeder.digest(of: old)])]
        try plugin(id, in: source, panel: "v2")
        try plugin(id, in: installed, panel: "v2")
        runWithoutBeingAbleToRecord()
        try plugin(id, in: installed, panel: "v1")
        XCTAssertEqual(seed(earlier: known).map(\.action), [.keptModified])
        XCTAssertEqual(try panel(id), "v1")
        XCTAssertEqual(seed(earlier: known), [])
        XCTAssertEqual(try panel(id), "v1")
    }

    func testEditingTheCurrentVersionIsNotReportedAsAnUpdate() throws {
        let id = uniqueID()
        try plugin(id, in: source)
        _ = seed()
        try plugin(id, in: installed, panel: "mine")
        XCTAssertEqual(seed(), [])
        XCTAssertEqual(try panel(id), "mine")
    }

    func testTheNoticeAppearsEvenWhenTheEditedManifestIsInvalid() throws {
        let host = ToastRecorder()
        manager.host = host
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try Data("{".utf8).write(to: installed.appendingPathComponent("\(id)/plugin.json"))
        try plugin(id, in: source, panel: "v2")
        _ = seed()
        let drained = expectation(description: "toasts delivered")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 5)
        XCTAssertTrue(host.toasts.contains { $0.contains("edited") && $0.contains(id) }, "\(host.toasts)")
    }

    /// These are the copies on `main` when the install record was introduced;
    /// an untouched one that skips this release must still be recognised.
    func testTheReleaseTableCoversEveryPluginVersionBeforeTheRecord() {
        let table = BundledPluginSeeder(source: source, destination: installed).earlierReleases
        for (name, prefixes) in ["com.example.docstats": ["e8421d97", "09f110a8", "60b3eca7", "1c847f23"],
                                 "com.example.jsonformatter": ["3eee78c2", "c49d10e8"],
                                 "com.example.markdownpreview": ["8e70e863", "7e01c7a2", "4dd83ec4", "a7d37d31"]] {
            for prefix in prefixes {
                XCTAssertTrue(table[name]?.contains { $0.hasPrefix(prefix) } == true, "\(name) \(prefix)")
            }
        }
    }

    func testAnUpdateAskingForMorePermissionsIsNotGrantedThem() throws {
        let id = uniqueID()
        try plugin(id, in: source, panel: "v1")
        _ = seed()
        try plugin(id, in: source, panel: "v2", permissions: ["storage", "network"])
        _ = seed()
        XCTAssertEqual(try panel(id), "v2")
        XCTAssertEqual(manager.grantStore.grant(for: id)?.permissions, ["storage"])
    }

    func testTheRealBundledPluginsInstallAndPassValidation() throws {
        let bundle = try XCTUnwrap(Bundle.main.resourceURL).appendingPathComponent("BundledPlugins")
        let changes = BundledPluginSeeder(source: bundle, destination: installed).run()
        XCTAssertEqual(changes.count, 3)
        manager.scan()
        XCTAssertEqual(manager.records.filter { $0.validated != nil }.count, 3)
    }
}

private final class ToastRecorder: PluginHostContext {
    var toasts: [String] = []
    var activeEditor: EditorController? { nil }
    var activeDoc: Document? { nil }
    var appVersion: String { "test" }
    func pluginToast(_ text: String) { toasts.append(text) }
    func setDocumentLanguage(_ id: String) -> Bool { false }
    func revealPanel(_ panel: PanelController) {}
    func panelsChanged() {}
}
