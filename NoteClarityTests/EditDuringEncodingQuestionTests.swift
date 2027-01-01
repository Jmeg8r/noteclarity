import XCTest
@testable import NoteClarity

/// A save asks what to do with characters its encoding cannot hold. Text that changes while
/// that question is open must not be marked as saved when the file got the earlier text.
final class EditDuringEncodingQuestionTests: XCTestCase {
    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    private let app = AppState.shared
    /// Set last in setup. nil means setup failed, and teardown has nothing of its own to undo.
    private var folder: URL?
    private var originalAskUnencodable: ((Document) -> AppState.UnencodableSaveChoice)!
    private var originalAskSave: ((Document) -> AppState.SaveChoice)!
    /// How often the encoding question was asked.
    private var asked = 0

    /// Latin-1 holds the first word and not the emoji.
    private let unsaved = "caf\u{E9} \u{1F600}"
    private let later = "later \u{1F600}"
    private let onDisk = Data("saved".utf8)

    override func setUpWithError() throws {
        // First, before anything is touched: these tests rewrite the session file of the
        // profile the app runs with, which the scheme makes a scratch one.
        try need(AppProfile.isIsolated, "NOTECLARITY_SUPPORT_DIR is not set, so this would touch the real profile")
        let created = FileManager.default.temporaryDirectory.appendingPathComponent("nc-encoding-question-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
        originalAskUnencodable = app.askUnencodableSave
        originalAskSave = app.askSaveBeforeClosing
        // Resolved, because the app stores resolved paths and /var is a link.
        folder = try FileSaver.target(of: created)
    }

    override func tearDownWithError() throws {
        guard let folder else { return }
        app.askUnencodableSave = originalAskUnencodable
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

    private func bytes(_ url: URL) -> Data? { try? Data(contentsOf: url) }

    private func edit(_ document: Document, to text: String) throws {
        app.controller(for: document).replaceAllUndoable(text)
        try need(document.isDirty && document.currentText == text, "the edit did not make the tab dirty")
    }

    /// A Latin-1 tab whose file holds "saved" and whose unsaved text Latin-1 cannot hold.
    private func latin1Tab() throws -> (document: Document, url: URL) {
        let url = folder!.appendingPathComponent("note.txt")
        try onDisk.write(to: url)
        app.open(urls: [url])
        let path = url.standardizedFileURL.path   // the form a tab's name is stored in
        let deadline = Date().addingTimeInterval(10)
        while app.activeDocument?.url?.path != path, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let document = app.activeDocument, document.url?.path == path else {
            throw Prerequisite(description: "note.txt did not open")
        }
        document.encoding = .latin1
        try edit(document, to: unsaved)
        try need(FileEncoding.latin1.encodeExact(unsaved) == nil, "Latin-1 can hold the text, so nothing would be asked")
        return (document, url)
    }

    /// Answers the question, after changing the text when `editing` is set.
    private func answer(_ choice: AppState.UnencodableSaveChoice, editing: Bool) {
        app.askUnencodableSave = { [unowned self] document in
            asked += 1
            if editing { app.controller(for: document).replaceAllUndoable(later) }
            return choice
        }
    }

    private var saidWhy: Bool {
        app.toasts.contains { $0.text.contains("changed while the question was open") && $0.text.contains("Nothing was saved") }
    }

    // MARK: P2-36 the text changes while the question is open

    func testConvertStopsWhenTheTextChangedDuringTheQuestion() throws {
        let (document, url) = try latin1Tab()
        answer(.convertToUTF8, editing: true)
        let saved = app.save(document)
        try need(asked == 1, "the question was asked \(asked) times")
        expect(saved, false, "the save reports that it did not save")
        expect(document.isDirty, true, "the text still counts as unsaved")
        expect(bytes(url), onDisk, "the file is left alone")
        expect(document.encoding, .latin1, "the encoding is not changed")
        expect(document.currentText, later, "the tab keeps the later text")
        expect(saidWhy, true, "a message says why")
    }

    func testSaveLossyStopsWhenTheTextChangedDuringTheQuestion() throws {
        let (document, url) = try latin1Tab()
        answer(.saveLossy, editing: true)
        let saved = app.save(document)
        try need(asked == 1, "the question was asked \(asked) times")
        expect(saved, false, "the save reports that it did not save")
        expect(document.isDirty, true, "the text still counts as unsaved")
        expect(bytes(url), onDisk, "the file is left alone")
        expect(document.currentText, later, "the tab keeps the later text")
        expect(saidWhy, true, "a message says why")
    }

    func testClosingKeepsATabWhoseTextChangedDuringTheQuestion() throws {
        let (document, url) = try latin1Tab()
        answer(.convertToUTF8, editing: true)
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        try need(asked == 1, "the question was asked \(asked) times")
        expect(ownTabs.map(\.currentText), [later], "the tab stays open with the later text")
        expect(document.isDirty, true, "the text still counts as unsaved")
        expect(bytes(url), onDisk, "the file is left alone")
    }

    // MARK: Controls: nothing changes while the question is open

    func testConvertWithoutAChangeSavesAsUTF8() throws {
        let (document, url) = try latin1Tab()
        answer(.convertToUTF8, editing: false)
        let saved = app.save(document)
        try need(asked == 1, "the question was asked \(asked) times")
        expect(saved, true, "the save reports success")
        expect(document.isDirty, false, "the text counts as saved")
        expect(bytes(url), Data(unsaved.utf8), "the file holds the text as UTF-8")
        expect(document.encoding, .utf8, "the tab is UTF-8 now")
    }

    func testSaveLossyWithoutAChangeSaves() throws {
        let (document, url) = try latin1Tab()
        answer(.saveLossy, editing: false)
        let saved = app.save(document)
        try need(asked == 1, "the question was asked \(asked) times")
        expect(saved, true, "the save reports success")
        expect(document.isDirty, false, "the text counts as saved")
        expect(bytes(url), FileEncoding.latin1.encodeLossy(unsaved), "the file holds the text with the emoji replaced")
        expect(document.encoding, .latin1, "the encoding is kept")
    }

    func testCancelWritesNothing() throws {
        let (document, url) = try latin1Tab()
        answer(.cancel, editing: false)
        let saved = app.save(document)
        try need(asked == 1, "the question was asked \(asked) times")
        expect(saved, false, "the save reports that it did not save")
        expect(document.isDirty, true, "the text still counts as unsaved")
        expect(bytes(url), onDisk, "the file is left alone")
    }
}
