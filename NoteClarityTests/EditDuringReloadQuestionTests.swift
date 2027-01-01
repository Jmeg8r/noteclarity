import XCTest
@testable import NoteClarity

/// A file changed outside the app, and the app asks whether to reload. Text that changes
/// while that question is open must not stay in a tab that Reload marks as saved.
final class EditDuringReloadQuestionTests: XCTestCase {
    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    private let app = AppState.shared
    /// Set last in setup. nil means setup failed, and teardown has nothing of its own to undo.
    private var folder: URL?
    private var originalAskReload: ((Document, Bool) -> Bool)!
    private var originalAskSave: ((Document) -> AppState.SaveChoice)!
    /// How often the reload question was asked, and whether it said that the text differs.
    private var asked = 0
    private var saidTextDiffers: Bool?
    /// Whether the edit made inside the question took place, and whether it left marks of
    /// unsaved lines.
    private var editedInQuestion = false
    private var markedInQuestion = false

    /// The tab's unsaved text, the text a plugin would put there during the question, and
    /// a text another program would write.
    private let mine = "mine\ntext\n"
    private let later = "later\ntext\n"
    private let theirs = "theirs\ntext\n"
    /// One text with its "é" as one code point and as two. Swift calls the two strings equal.
    private let composed = "caf\u{E9}\ntext\n"
    private let decomposed = "cafe\u{301}\ntext\n"

    override func setUpWithError() throws {
        // First, before anything is touched: these tests rewrite the session file of the
        // profile the app runs with, which the scheme makes a scratch one.
        try need(AppProfile.isIsolated, "NOTECLARITY_SUPPORT_DIR is not set, so this would touch the real profile")
        let created = FileManager.default.temporaryDirectory.appendingPathComponent("nc-reload-question-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
        originalAskReload = app.askReload
        originalAskSave = app.askSaveBeforeClosing
        // Resolved, because the app stores resolved paths and /var is a link.
        folder = try FileSaver.target(of: created)
    }

    override func tearDownWithError() throws {
        guard let folder else { return }
        app.askReload = originalAskReload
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

    private func text(of document: Document) -> [UInt8] { Array(document.currentText.utf8) }

    private func withCRLF(_ text: String) -> Data { Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8) }
    private var mineWithCRLF: Data { withCRLF(mine) }

    private func unsavedTab() throws -> (document: Document, url: URL) { try unsavedTab(holding: mine) }

    /// An active tab on a UTF-8 file with LF endings, holding `mine` as unsaved text, so
    /// that a change to the file is asked about.
    private func unsavedTab(holding mine: String) throws -> (document: Document, url: URL) {
        let url = folder!.appendingPathComponent("note.txt")
        try Data("saved\ntext\n".utf8).write(to: url)
        app.open(urls: [url])
        let path = url.standardizedFileURL.path   // the form a tab's name is stored in
        let deadline = Date().addingTimeInterval(10)
        while app.activeDocument?.url?.path != path, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let document = app.activeDocument, document.url?.path == path else {
            throw Prerequisite(description: "note.txt did not open")
        }
        try need(document.encoding == .utf8 && document.lineEnding == .lf, "the file was not read as UTF-8 with LF")
        app.controller(for: document).replaceAllUndoable(mine)
        try need(document.isDirty && document.currentText.utf8.elementsEqual(mine.utf8), "the edit did not make the tab dirty with this text")
        return (document, url)
    }

    /// Answers the question, after changing the text to `text` when one is given.
    private func answer(reload: Bool, editingTo text: String? = nil) {
        editedInQuestion = false
        app.askReload = { [unowned self] document, textDiffers in
            asked += 1
            saidTextDiffers = textDiffers
            if let text {
                app.controller(for: document).replaceAllUndoable(text)
                editedInQuestion = document.currentText.utf8.elementsEqual(text.utf8)
                markedInQuestion = !document.lineMarkers.changedUnsaved.isEmpty
            }
            return reload
        }
    }

    /// Another program rewrites the file, and the app looks at its files again.
    private func rewrite(_ url: URL, with data: Data?) throws {
        let data = try XCTUnwrap(data, "the test's file contents could not be encoded")
        try data.write(to: url)
        app.recheckAllDocumentsForExternalChanges()
    }

    /// The question was asked once, with or without "the text differs", and an edit inside
    /// it took place or was not made.
    private func needAskedOnce(textDiffers: Bool, withAnEdit: Bool) throws {
        try need(asked == 1, "the question was asked \(asked) times")
        try need(saidTextDiffers == textDiffers, "the question said the text differs: \(String(describing: saidTextDiffers))")
        try need(editedInQuestion == withAnEdit, "the edit inside the question took place: \(editedInQuestion)")
    }

    // MARK: P2-37 only the encoding or the line endings differ, and the text changes during the question

    func testReloadLeavesTheTabUnsavedWhenOnlyLineEndingsDifferedAndTheTextChangedDuringTheQuestion() throws {
        let (document, url) = try unsavedTab()
        answer(reload: true, editingTo: later)
        try rewrite(url, with: mineWithCRLF)
        try needAskedOnce(textDiffers: false, withAnEdit: true)
        expect(document.isDirty, true, "the tab counts as unsaved")
        expect(text(of: document), Array(later.utf8), "the tab keeps the later text")
        expect(document.lineEnding, .crlf, "the tab has the file's line endings")
    }

    func testReloadLeavesTheTabUnsavedWhenOnlyTheEncodingDifferedAndTheTextChangedDuringTheQuestion() throws {
        let (document, url) = try unsavedTab()
        answer(reload: true, editingTo: later)
        try rewrite(url, with: FileEncoding.utf16le.encodeExact(mine))
        try needAskedOnce(textDiffers: false, withAnEdit: true)
        expect(document.isDirty, true, "the tab counts as unsaved")
        expect(text(of: document), Array(later.utf8), "the tab keeps the later text")
        expect(document.encoding, .utf16le, "the tab has the file's encoding")
    }

    func testTheReloadCommandLeavesTheTabUnsavedWhenTheTextChangedDuringTheQuestion() throws {
        let (document, url) = try unsavedTab()
        // Keep Mine for the change itself, so that the Reload command is what reloads.
        answer(reload: false)
        try rewrite(url, with: mineWithCRLF)
        try needAskedOnce(textDiffers: false, withAnEdit: false)
        asked = 0
        answer(reload: true, editingTo: later)
        app.reloadActiveFromDisk()
        try needAskedOnce(textDiffers: false, withAnEdit: true)
        expect(document.isDirty, true, "the tab counts as unsaved")
        expect(text(of: document), Array(later.utf8), "the tab keeps the later text")
        expect(document.lineEnding, .crlf, "the tab has the file's line endings")
    }

    /// Not in `check-red.sh`. Swift's `==` calls these two texts equal; their bytes differ.
    func testReloadLeavesTheTabUnsavedWhenTheChangeOnlyDecomposedACharacter() throws {
        try need(decomposed == composed && !decomposed.utf8.elementsEqual(composed.utf8), "the two texts are not equal as strings with different bytes")
        let (document, url) = try unsavedTab(holding: composed)
        answer(reload: true, editingTo: decomposed)
        try rewrite(url, with: withCRLF(composed))
        try needAskedOnce(textDiffers: false, withAnEdit: true)
        expect(document.isDirty, true, "the tab counts as unsaved")
        expect(text(of: document), Array(decomposed.utf8), "the tab keeps the later text, byte for byte")
    }

    /// Not in `check-red.sh`. What the unsaved mark is for: closing the tab asks.
    func testClosingAfterSuchAReloadAsks() throws {
        let (document, url) = try unsavedTab()
        answer(reload: true, editingTo: later)
        try rewrite(url, with: mineWithCRLF)
        try needAskedOnce(textDiffers: false, withAnEdit: true)
        var askedToSave = 0
        app.askSaveBeforeClosing = { _ in askedToSave += 1; return .cancel }
        app.requestClose(document)
        expect(askedToSave, 1, "closing asks about the unsaved text")
        expect(ownTabs.map { text(of: $0) }, [Array(later.utf8)], "the tab stays open with the later text")
    }

    // MARK: Controls

    func testReloadWithoutAChangeTakesTheLineEndings() throws {
        let (document, url) = try unsavedTab()
        answer(reload: true)
        try rewrite(url, with: mineWithCRLF)
        try needAskedOnce(textDiffers: false, withAnEdit: false)
        expect(text(of: document), Array(mine.utf8), "the tab shows the file's text")
        expect(document.isDirty, false, "the tab counts as saved")
        expect(document.lineEnding, .crlf, "the tab has the file's line endings")
    }

    func testKeepMineAfterAChangeKeepsIt() throws {
        let (document, url) = try unsavedTab()
        answer(reload: false, editingTo: later)
        try rewrite(url, with: mineWithCRLF)
        try needAskedOnce(textDiffers: false, withAnEdit: true)
        expect(text(of: document), Array(later.utf8), "the tab keeps the later text")
        expect(document.isDirty, true, "the tab counts as unsaved")
        expect(document.lineEnding, .lf, "the tab keeps its line endings")
    }

    func testReloadShowsTheFileWhenItsTextDifferedFromTheStart() throws {
        let (document, url) = try unsavedTab()
        answer(reload: true, editingTo: later)
        try rewrite(url, with: Data(theirs.utf8))
        try needAskedOnce(textDiffers: true, withAnEdit: true)
        expect(text(of: document), Array(theirs.utf8), "the tab shows the file's text")
        expect(document.isDirty, false, "the tab counts as saved")
    }

    /// Not in `check-red.sh`: it passes on `de1c01a`. When the file's text differed from the
    /// start, Reload replaces the text even if an edit during the question made it equal,
    /// and the replacement clears the marks of unsaved lines.
    func testReloadClearsTheUnsavedMarksWhenAnEditMadeTheTextEqualToTheFile() throws {
        let (document, url) = try unsavedTab()
        answer(reload: true, editingTo: theirs)
        try rewrite(url, with: Data(theirs.utf8))
        try needAskedOnce(textDiffers: true, withAnEdit: true)
        try need(markedInQuestion, "the edit inside the question left no marks of unsaved lines")
        expect(text(of: document), Array(theirs.utf8), "the tab shows the file's text")
        expect(document.isDirty, false, "the tab counts as saved")
        expect(document.lineMarkers.changedUnsaved.isEmpty, true, "no line is marked as unsaved")
    }
}
