import XCTest
@testable import NoteClarity

/// What another program does to a file while a question is open, or while the app is
/// closed, must not make the app write or show a file the user did not choose.
final class SavingQuestionTests: XCTestCase {
    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    private let app = AppState.shared
    /// Set last in setup. nil means setup failed, and teardown has nothing of its own to undo.
    private var folder: URL?
    private var originalConfirm: ((Document) -> Bool)!
    private var originalAskSave: ((Document) -> AppState.SaveChoice)!

    override func setUpWithError() throws {
        // First, before anything is touched: these tests rewrite the session file of the
        // profile the app runs with, which the scheme makes a scratch one.
        try need(AppProfile.isIsolated, "NOTECLARITY_SUPPORT_DIR is not set, so this would touch the real profile")
        let created = FileManager.default.temporaryDirectory.appendingPathComponent("nc-question-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
        // Resolved, because the app stores resolved paths and /var is a link.
        originalConfirm = app.confirmMixedEndingsSave
        originalAskSave = app.askSaveBeforeClosing
        folder = try FileSaver.target(of: created)
    }

    override func tearDownWithError() throws {
        guard let folder else { return }
        app.confirmMixedEndingsSave = originalConfirm
        app.askSaveBeforeClosing = originalAskSave
        for document in ownTabs {
            document.isDirty = false
            app.requestClose(document)
        }
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: Helpers

    /// A failure in setup throws, so it cannot pass for the behaviour under test.
    private func need(_ condition: Bool, _ what: String) throws {
        if !condition { throw Prerequisite(description: what) }
    }

    private func expect<T: Equatable>(_ actual: @autoclosure () throws -> T, _ expected: T, _ what: String, line: UInt = #line) {
        XCTAssertEqual(try actual(), expected, "BEHAVIOUR: \(what)", line: line)
    }

    /// Tabs with a name in this test's own folder, in the form a tab's name is stored in.
    private var ownTabs: [Document] {
        guard let folder else { return [] }
        let prefix = folder.standardizedFileURL.path + "/"
        return app.documents.filter { $0.url?.path.hasPrefix(prefix) == true }
    }

    /// Only used after setup, which sets the folder.
    private func path(_ name: String) -> URL { folder!.appendingPathComponent(name) }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = path(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func point(_ link: URL, to target: URL) throws {
        try? FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    }

    private func contents(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    private func open(_ url: URL) throws -> Document {
        app.open(urls: [url])
        let path = url.standardizedFileURL.path   // the form a tab's name is stored in
        let deadline = Date().addingTimeInterval(10)
        while app.activeDocument?.url?.path != path, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let document = app.activeDocument, document.url?.path == path else {
            throw Prerequisite(description: "\(url.lastPathComponent) did not open")
        }
        return document
    }

    private func edit(_ document: Document, to text: String) throws {
        app.controller(for: document).replaceAllUndoable(text)
        try need(document.isDirty && document.currentText == text, "the edit did not make the tab dirty")
    }

    private var sessionURL: URL { AppState.supportDirectory.appendingPathComponent("session.json") }

    /// Saves the session with only `document` in it, closes the tab, changes the disk
    /// as another program would while the app is closed, and restores.
    private func reopen(_ document: Document, without fields: [String] = [], whileClosed: () throws -> Void) throws {
        try need(!document.isDirty, "the tab has a draft, so its file would not be read")
        let path = try XCTUnwrap(document.url?.path)
        app.saveSession()
        var session = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
        var entries = try XCTUnwrap(session["docs"] as? [[String: Any]]).filter { $0["path"] as? String == path }
        try need(entries.count == 1, "expected one session entry, found \(entries.count)")
        fields.forEach { entries[0][$0] = nil }
        session["docs"] = entries
        session["activeIndex"] = 0
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        app.requestClose(document)
        try need(ownTabs.isEmpty, "the tab under test did not close")
        try whileClosed()
        app.restoreSession()
    }

    // MARK: P2-10 a file moved away during the close or quit question

    func testClosingDoesNotRecreateAFileMovedDuringTheQuestion() throws {
        let old = try file("old.txt", "saved"), new = path("new.txt")
        let document = try open(old)
        try edit(document, to: "edited")
        var moved = false
        app.askSaveBeforeClosing = { _ in
            moved = (try? FileManager.default.moveItem(at: old, to: new)) != nil
            return .save
        }
        app.requestClose(document)
        try need(moved, "the file was not moved")
        expect(contents(old), nil, "nothing is written at the old name")
        expect(contents(new), "saved", "the moved file is left alone")
        expect(ownTabs.map(\.currentText), ["edited"], "the tab stays open with its text")
        expect(document.isDirty, true, "the text still counts as unsaved")
        expect(app.toasts.contains { $0.text.contains("nothing was saved") && $0.text.contains(old.path) }, true, "a message says so")
        // The user knows now, so the same answer writes the file.
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        expect(contents(old), "edited", "a second close saves")
    }

    func testClosingOthersDoesNotRecreateAFileMovedDuringAnEarlierQuestion() throws {
        let keep = try open(file("keep.txt", "keep"))
        let first = try file("first.txt", "one"), second = try file("second.txt", "two")
        let moved = path("moved.txt")
        let one = try open(first), two = try open(second)
        try edit(one, to: "one edited")
        try edit(two, to: "two edited")
        try need(app.documents.filter(\.isDirty).count == 2, "another tab is dirty too")
        var asked: [UUID] = [], markedBeforeItsQuestion = false
        app.askSaveBeforeClosing = { document in
            asked.append(document.id)
            if document.id == one.id {
                try? FileManager.default.moveItem(at: second, to: moved)
                self.app.recheckAllDocumentsForExternalChanges()
            } else {
                markedBeforeItsQuestion = document.fileState == .missing
            }
            return .save
        }
        app.closeOthers(keeping: keep)
        try need(asked == [one.id, two.id], "both tabs were not asked about, in order")
        try need(markedBeforeItsQuestion, "the second tab was not marked before its question")
        try need(contents(moved) == "two", "the file was not moved")
        expect(contents(first), "one edited", "the first tab is saved")
        expect(contents(second), nil, "nothing is written at the old name")
        expect(ownTabs.map(\.currentText).sorted(), ["keep", "two edited"], "the tab stays open with its text")
    }

    func testQuittingDoesNotRecreateAFileMovedDuringAnyQuestion() throws {
        let first = try file("first.txt", "one"), second = try file("second.txt", "two")
        let moved = path("moved.txt")
        let one = try open(first), two = try open(second)
        try edit(one, to: "one edited")
        try edit(two, to: "two edited")
        try need(app.documents.filter(\.isDirty).count == 2, "another tab is dirty too")
        // The second file goes during the first tab's question, and its own watcher marks the tab.
        var asked: [UUID] = [], markedBeforeItsQuestion = false
        app.askSaveBeforeClosing = { document in
            asked.append(document.id)
            if document.id == one.id {
                try? FileManager.default.moveItem(at: second, to: moved)
                let deadline = Date().addingTimeInterval(10)
                while two.fileState != .missing, Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                }
            } else {
                markedBeforeItsQuestion = document.fileState == .missing
            }
            return .save
        }
        expect(app.handleTermination() == .terminateCancel, true, "the quit stops")
        try need(asked == [one.id, two.id], "both tabs were not asked about, in order")
        try need(markedBeforeItsQuestion, "the second tab was not marked before its question")
        try need(contents(moved) == "two", "the file was not moved")
        expect(contents(first), "one edited", "the first tab is saved")
        expect(contents(second), nil, "nothing is written at the old name")
        expect(app.documents.contains { $0.id == two.id }, true, "the tab stays open")
        expect(two.currentText, "two edited", "the text is still there")
        expect(two.isDirty, true, "the text still counts as unsaved")
    }

    /// Control: a file the user was already told is gone is still recreated.
    func testClosingRecreatesAFileTheUserWasToldIsMissing() throws {
        let url = try file("gone.txt", "saved")
        let document = try open(url)
        try edit(document, to: "edited")
        try FileManager.default.removeItem(at: url)
        app.recheckAllDocumentsForExternalChanges()
        try need(document.fileState == .missing, "the tab does not say its file is missing")
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        expect(contents(url), "edited", "the file is written again")
        expect(ownTabs.count, 0, "the tab closes")
    }

    // MARK: P2-11 a link redirected while the app was closed

    func testAReopenedTabKeepsItsFileWhenItsLinkWasRedirected() throws {
        let mine = try file("mine.txt", "mine"), other = try file("other.txt", "other")
        let link = path("link.txt")
        try point(link, to: mine)
        try reopen(open(link)) { try point(link, to: other) }
        expect(ownTabs.map(\.currentText), ["mine"], "the tab shows the file it had")
        expect(ownTabs.first?.file?.path, mine.path, "the tab saves to the file it had")
    }

    func testATabWhoseFileIsGoneDoesNotReopenAsAnotherFile() throws {
        let mine = try file("mine.txt", "mine"), other = try file("other.txt", "other")
        let link = path("link.txt")
        try point(link, to: mine)
        try reopen(open(link)) {
            try FileManager.default.removeItem(at: mine)
            try point(link, to: other)
        }
        expect(ownTabs.map(\.currentText), [], "no tab shows the other file")
    }

    /// The document's own path is now a link to another file.
    func testATabWhosePathBecameALinkDoesNotReopenAsAnotherFile() throws {
        let mine = try file("mine.txt", "mine"), other = try file("other.txt", "other")
        try reopen(open(mine)) { try point(mine, to: other) }
        expect(ownTabs.map(\.currentText), [], "no tab shows the other file")
    }

    /// Control: a file edited or saved anew at its own path is simply read again.
    func testAReopenedTabShowsWhatItsFileHoldsNow() throws {
        let url = try file("plain.txt", "before")
        try reopen(open(url)) { try Data("after".utf8).write(to: url, options: .atomic) }
        expect(ownTabs.map(\.currentText), ["after"], "the tab shows the file as it is now")
    }

    /// Control: a session from a version that stored no file details is read by name.
    func testATabFromAnOlderSessionReopensByName() throws {
        let mine = try file("mine.txt", "mine"), other = try file("other.txt", "other")
        let link = path("link.txt")
        try point(link, to: mine)
        try reopen(open(link), without: ["target", "disk"]) { try point(link, to: other) }
        expect(ownTabs.map(\.currentText), ["other"], "the tab reopens with what its name leads to")
    }

    // MARK: P2-12 a tag or access list added during a question

    func testATagAndAnAccessRuleAddedDuringAQuestionSurviveTheSave() throws {
        for (name, isHardLinked) in [("replaced.txt", false), ("in-place.txt", true)] {
            let url = try file(name, "a\r\nb\n"), sibling = path("second-name.txt")
            if isHardLinked { try FileManager.default.linkItem(at: url, to: sibling) }
            let before = try XCTUnwrap(FileStamp.of(url)).identity
            let document = try open(url)
            try edit(document, to: "a\nb\nc\n")
            var added = false
            app.confirmMixedEndingsSave = { _ in
                added = setxattr(url.path, "com.example.tag", "v", 1, 0, 0) == 0
                    && Self.run("/bin/chmod", ["+a", "everyone deny execute", url.path]) != nil
                return true
            }
            let saved = app.save(document)
            try need(added, "the tag or the rule was not added")
            expect(saved, true, "\(name): the save goes through")
            expect(contents(url)?.contains("c"), true, "\(name): the text is written")
            // A new file was put in place for the one, and the file itself rewritten for the other.
            expect(try FileStamp.of(url)?.identity == before, isHardLinked, "\(name): the write went the expected way")
            if isHardLinked { expect(contents(sibling), contents(url), "\(name): both names have the text") }
            var tag = [UInt8](repeating: 0, count: 8)
            let length = getxattr(url.path, "com.example.tag", &tag, tag.count, 0, 0)
            expect(String(decoding: tag.prefix(max(0, length)), as: UTF8.self), "v", "\(name): the tag is kept")
            expect(Self.run("/bin/ls", ["-le", url.path])?.contains("everyone deny execute"), true, "\(name): the rule is kept")
        }
    }

    /// The output, or nil when the command failed.
    private static func run(_ command: String, _ arguments: [String]) -> String? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = arguments
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: output, as: UTF8.self) : nil
    }
}
