import XCTest
@testable import NoteClarity

/// What happens to the session file on disk when the app cannot look at it.
final class SessionFileTests: XCTestCase {
    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    private let app = AppState.shared
    private let support = AppState.supportDirectory
    private var session: URL { support.appendingPathComponent("session.json") }
    private var drafts: URL { support.appendingPathComponent("Drafts") }
    private var original: Data?
    private var isReady = false
    /// Messages of earlier tests that are still shown.
    private var shown: Set<UUID> = []
    private var modes: [(url: URL, mode: mode_t)] = []
    private var panels = (sidebar: true, right: false, bottom: false)
    private let recentsKey = "nc.recentFiles"
    private var recents: (shown: [String], stored: [String]?) = ([], nil)

    /// A session of an earlier run. The app ignores the extra field and never writes it.
    private let earlier = Data("""
        {"docs": [], "activeIndex": 0, "sidebarVisible": true, "rightPanelVisible": true,
         "bottomPanelVisible": true, "from": "an earlier run"}
        """.utf8)

    override func setUpWithError() throws {
        try need(AppProfile.isIsolated, "NOTECLARITY_SUPPORT_DIR is not set, so this would touch the real profile")
        try XCTSkipIf(getuid() == 0, "root can look into every folder")
        shown = Set(app.toasts.map(\.id))
        modes = try [support, drafts].map { ($0, try mode(of: $0)) }
        panels = (app.sidebarVisible, app.rightPanelVisible, app.bottomPanelVisible)
        recents = (app.recentFiles, AppProfile.defaults.stringArray(forKey: recentsKey))
        original = try? Data(contentsOf: session)
        try earlier.write(to: session)
        isReady = true
    }

    override func tearDownWithError() throws {
        guard isReady else { return }
        for (url, mode) in modes { try setMode(mode, url) }
        // A restore that finds no session also ends a pause of the backups.
        try? FileManager.default.removeItem(at: session)
        app.restoreSession()
        (app.sidebarVisible, app.rightPanelVisible, app.bottomPanelVisible) = panels
        app.recentFiles = recents.shown
        if let stored = recents.stored {
            AppProfile.defaults.set(stored, forKey: recentsKey)
        } else {
            AppProfile.defaults.removeObject(forKey: recentsKey)
        }
        // Deletes the drafts of the test and ends a failure it caused.
        app.saveSession()
        app.toasts.removeAll { !shown.contains($0.id) }
        try FileManager.default.removeItem(at: session)
        if let original { try original.write(to: session) }
    }

    private func need(_ condition: Bool, _ what: String) throws {
        if !condition { throw Prerequisite(description: what) }
    }

    private func setMode(_ mode: mode_t, _ url: URL) throws {
        try need(chmod(url.path, mode) == 0, "chmod \(url.lastPathComponent)")
    }

    private func mode(of url: URL) throws -> mode_t {
        var info = stat()
        try need(stat(url.path, &info) == 0, "stat \(url.lastPathComponent)")
        return info.st_mode & 0o7777
    }

    private func isTold(_ text: String) -> Bool {
        app.toasts.contains { !shown.contains($0.id) && $0.text.contains(text) }
    }

    private func expectEarlierSessionIsKept(line: UInt = #line) {
        XCTAssertEqual(try? Data(contentsOf: session), earlier, "BEHAVIOUR: the earlier session was replaced", line: line)
        XCTAssertEqual(isTold("Session backups are paused"), true, "BEHAVIOUR: nothing was said", line: line)
    }

    func testASessionInAFolderThatCannotBeSearchedIsKept() throws {
        try setMode(0o600, support)
        defer { chmod(support.path, 0o755) }
        app.restoreSession()
        try setMode(0o755, support)
        app.saveSession()
        expectEarlierSessionIsKept()
    }

    /// For example when the folder is a link to a disk that is not connected yet.
    func testASessionInAFolderThatIsAwayIsKept() throws {
        let away = support.deletingLastPathComponent().appendingPathComponent("away-\(UUID().uuidString)")
        let files = FileManager.default
        try files.moveItem(at: support, to: away)
        do {
            defer {
                try? files.removeItem(at: support)
                try? files.moveItem(at: away, to: support)
            }
            try files.createSymbolicLink(at: support, withDestinationURL: away.appendingPathExtension("missing"))
            app.restoreSession()
        }
        app.saveSession()
        expectEarlierSessionIsKept()
    }

    func testASessionThatIsALinkLeadingNowhereIsKept() throws {
        let elsewhere = support.appendingPathComponent("elsewhere-\(UUID().uuidString).json")
        try FileManager.default.removeItem(at: session)
        try FileManager.default.createSymbolicLink(at: session, withDestinationURL: elsewhere)
        defer { try? FileManager.default.removeItem(at: elsewhere) }
        app.restoreSession()
        try earlier.write(to: elsewhere)
        app.saveSession()
        expectEarlierSessionIsKept()
    }

    /// This already worked. It is not in check-red.sh, because the pause it causes would last
    /// into the tests after it on the old code.
    func testASessionThatCannotBeReadIsKept() throws {
        try setMode(0, session)
        app.restoreSession()
        app.saveSession()
        try setMode(0o644, session)
        expectEarlierSessionIsKept()
    }

    /// Control: a first run has no session, and its backups are written.
    func testWithoutASessionBackupsAreWritten() throws {
        try FileManager.default.removeItem(at: session)
        app.restoreSession()
        app.saveSession()
        XCTAssertNotNil(try? Data(contentsOf: session))
    }

    /// Control: a session that can be read is restored, and later backups replace it.
    func testAReadableSessionIsReplacedByTheNextBackup() throws {
        app.bottomPanelVisible = false
        app.restoreSession()
        XCTAssertTrue(app.bottomPanelVisible, "the session was not restored")
        app.saveSession()
        XCTAssertNotNil(try? Data(contentsOf: session))
        XCTAssertNotEqual(try? Data(contentsOf: session), earlier)
    }

    private func saved() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: session)) as? [String: Any])
    }

    private func savedEntry(of document: Document) throws -> [String: Any] {
        try XCTUnwrap((saved()["docs"] as? [[String: Any]])?.first { $0["id"] as? String == document.id.uuidString })
    }

    private func edit(_ document: Document, to text: String) {
        app.controller(for: document).setTextProgrammatic(text)
        document.isDirty = true
    }

    private func close(_ document: Document) {
        document.isDirty = false
        app.requestClose(document)
    }

    /// Makes the backup that follows fail to write its draft, and shows that it ran.
    private func saveWhileDraftsCannotBeSearched() throws {
        try need(saved()["sidebarVisible"] as? Bool == true, "the session before has no sidebar")
        app.sidebarVisible = false
        try setMode(0, drafts)
        defer { chmod(drafts.path, 0o700) }
        app.saveSession()
        XCTAssertEqual(try saved()["sidebarVisible"] as? Bool, false, "the session was not saved")
        XCTAssertTrue(isTold("Could not save session backups"), "nothing was said")
    }

    /// The session keeps naming the last good draft while the Drafts folder cannot be searched.
    func testTheLastGoodDraftIsStillNamedWhenDraftsCannotBeSearched() throws {
        let document = app.newDocument()
        defer { close(document) }
        app.sidebarVisible = true
        edit(document, to: "first")
        app.saveSession()
        let before = try XCTUnwrap(savedEntry(of: document)["draft"] as? String)
        edit(document, to: "second")
        try saveWhileDraftsCannotBeSearched()
        XCTAssertEqual(try savedEntry(of: document)["draft"] as? String, before, "BEHAVIOUR: the session forgot the draft")
        XCTAssertEqual(try String(contentsOf: drafts.appendingPathComponent(before), encoding: .utf8), "first")
    }

    /// Opens a document with a draft of A.txt in the session, then saves it as B.txt.
    private func withDraftOfASavedAsB(_ body: (Document, _ draft: URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = app.newDocument()
        defer { close(document) }
        app.sidebarVisible = true
        edit(document, to: "first")
        try need(app.saveAs(document, to: folder.appendingPathComponent("A.txt")), "save as A")
        edit(document, to: "draft of A")
        app.saveSession()
        let draft = try XCTUnwrap(savedEntry(of: document)["draft"] as? String)
        try need(app.saveAs(document, to: folder.appendingPathComponent("B.txt")), "save as B")
        try body(document, drafts.appendingPathComponent(draft))
    }

    private func expectBWithoutADraft(_ document: Document, line: UInt = #line) throws {
        let entry = try savedEntry(of: document)
        XCTAssertNil(entry["draft"], "BEHAVIOUR: the session names a draft that is gone", line: line)
        for key in ["path", "target"] {
            XCTAssertEqual((entry[key] as? String).map { URL(fileURLWithPath: $0).lastPathComponent }, "B.txt",
                           "BEHAVIOUR: the \(key) went back to the other file", line: line)
        }
    }

    /// A draft that a later backup no longer needed is deleted, and must not be named again:
    /// its entry would also bring back the file it was a draft of.
    func testADeletedDraftIsNotNamedAgain() throws {
        try withDraftOfASavedAsB { document, draft in
            app.saveSession()
            try need(!FileManager.default.fileExists(atPath: draft.path), "the draft of A is still there")
            edit(document, to: "newer edit of B")
            try saveWhileDraftsCannotBeSearched()
            try expectBWithoutADraft(document)
        }
    }

    /// The same for a draft that someone else deleted, once a backup has noticed, even if that
    /// backup could not save the session.
    func testADraftSeenToBeGoneIsNotNamedAgain() throws {
        try withDraftOfASavedAsB { document, draft in
            edit(document, to: "newer edit of B")
            try FileManager.default.removeItem(at: draft)
            do {
                try setMode(0o500, drafts)
                try setMode(0o500, support)
                defer { chmod(support.path, 0o700); chmod(drafts.path, 0o700) }
                app.saveSession()
            }
            try need(savedEntry(of: document)["draft"] as? String == draft.lastPathComponent, "the session was saved")
            try saveWhileDraftsCannotBeSearched()
            try expectBWithoutADraft(document)
        }
    }
}
