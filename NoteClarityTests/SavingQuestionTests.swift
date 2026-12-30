import XCTest
@testable import NoteClarity

/// What another program does to a file while a question is open must not make the app
/// write a file the user did not choose, or lose what that program added.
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
        expect(Set(ownTabs.map(\.id)), [keep.id, two.id], "the refused tab stays open")
        expect(two.currentText, "two edited", "it keeps its text")
        expect(two.isDirty, true, "the text still counts as unsaved")
        expect(two.fileState == .missing, true, "the tab says its file is missing")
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
                added = (try? (url as NSURL).setResourceValue(["Review"], forKey: .tagNamesKey)) != nil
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
            // A new URL, because one that was used keeps the values it read.
            let tags = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.tagNamesKey]).tagNames
            expect(tags, ["Review"], "\(name): the Finder tag is kept")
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
