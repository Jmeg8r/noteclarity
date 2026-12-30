import XCTest
@testable import NoteClarity

/// A save writes only the document's line ending, whatever line endings the buffer holds
/// (the file side of P2-21 and P2-22), and a draft that holds a carriage return restores
/// with its positions on the same text (P2-25). The buffer itself is not converted.
///
/// `check-red.sh` runs this file against the source before the fix, so it uses only API
/// that source has. The two rules of `TextFidelityTests` hold here too:
/// - every assertion about behaviour goes through `expect`, which tags its message;
/// - everything a test merely needs goes through `need` or throws, so it can never be
///   counted as the behaviour failing.
final class StrayCarriageReturnTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalFind: (query: String, replacement: String, options: SearchOptions, scope: NSRange?,
                               message: String, zeroLength: Int?)!

    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    override func setUpWithError() throws {
        // Resolved first and appended as a directory, so it compares equal to the parent
        // that `isInFolder` computes from a document's URL.
        folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("nc-straycr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let find = app.findState
        originalFind = (find.query, find.replacement, find.options, find.scopeRange,
                        find.message, find.lastZeroLengthMatchLocation)
    }

    override func tearDownWithError() throws {
        for document in app.documents where isInFolder(document.url) {
            document.isDirty = false
            app.requestClose(document)
        }
        // After the tabs are closed: activating another tab clears the selection scope.
        let find = app.findState
        find.query = originalFind.query
        find.replacement = originalFind.replacement
        find.options = originalFind.options
        find.scopeRange = originalFind.scope
        // Last: setting the query and the options clears the match position.
        find.message = originalFind.message
        find.lastZeroLengthMatchLocation = originalFind.zeroLength
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: - Behaviour and prerequisites

    private func expect<T: Equatable>(_ actual: @autoclosure () throws -> T, _ expected: @autoclosure () throws -> T,
                                      _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(try actual(), try expected(), "BEHAVIOUR: \(what)", file: file, line: line)
    }

    private func need(_ condition: @autoclosure () throws -> Bool, _ what: String) throws {
        guard try condition() else { throw Prerequisite(description: what) }
    }

    // MARK: - Helpers

    private func isInFolder(_ url: URL?) -> Bool {
        url?.resolvingSymlinksInPath().deletingLastPathComponent() == folder
    }

    private func same(_ a: URL?, _ b: URL) -> Bool {
        a?.resolvingSymlinksInPath() == b.resolvingSymlinksInPath()
    }

    private func units(_ text: String) -> [UInt16] { Array(text.utf16) }

    /// Opens a new file holding `text` and returns its editor, which is the active one.
    private func editor(_ name: String, _ text: String) throws -> EditorController {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        app.open(urls: [url])
        let deadline = Date().addingTimeInterval(10)
        while !same(app.activeDocument?.url, url), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let document = app.activeDocument, same(document.url, url), let controller = document.controller else {
            throw Prerequisite(description: "could not open \(name) in an editor")
        }
        try need(units(controller.text) == units(LineEnding.normalizeToLF(text)), "\(name) did not open with the test's text")
        return controller
    }

    private func find(_ query: String, replace replacement: String, regex: Bool = false, scope: NSRange? = nil) {
        let find = app.findState
        find.query = query
        find.replacement = replacement
        var options = SearchOptions()
        options.useRegex = regex
        options.caseSensitive = true
        options.inSelection = scope != nil
        find.options = options
        find.scopeRange = scope
    }

    private var sessionURL: URL { AppState.supportDirectory.appendingPathComponent("session.json") }
    private var draftsFolder: URL { AppState.supportDirectory.appendingPathComponent("Drafts", isDirectory: true) }

    /// Saves the session with `controller`'s tab as an unsaved draft, puts `draft`, `bookmarks`
    /// and `cursor` in its place as an earlier build would have stored them, and restores.
    private func restoreDraft(of controller: EditorController, draft: String, bookmarks: [Int],
                              cursor: Int) throws -> Document {
        let url = try XCTUnwrap(controller.document.url)
        controller.replaceAllUndoable("unsaved text that makes this tab a draft")
        try need(controller.document.isDirty, "the tab is not dirty, so no draft would be written")
        app.saveSession()
        var session = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
        let all = try XCTUnwrap(session["docs"] as? [[String: Any]])
        var entry = try XCTUnwrap(all.first { same(($0["path"] as? String).map { URL(fileURLWithPath: $0) }, url) })
        let name = try XCTUnwrap(entry["draft"] as? String)
        try Data(draft.utf8).write(to: draftsFolder.appendingPathComponent(name))
        entry["bookmarks"] = bookmarks
        entry["cursor"] = cursor
        session["docs"] = [entry]
        session["activeIndex"] = 0
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        controller.document.isDirty = false
        app.requestClose(controller.document)
        try need(!app.documents.contains { same($0.url, url) }, "the tab under test did not close")
        app.restoreSession()
        guard let restored = app.documents.last(where: { same($0.url, url) }) else {
            throw Prerequisite(description: "the draft tab was not restored")
        }
        try need(restored.isDirty, "the tab was restored from the file, not from its draft")
        // The saved cursor is applied when the tab's editor is made, which is on activation.
        app.activate(restored)
        try need(restored.controller != nil, "the restored tab has no editor")
        return restored
    }

    /// The UTF-16 offset where each line of `text` starts, counted on LF alone.
    private func lineStarts(_ text: String) -> [Int] {
        var starts = [0]
        for (offset, unit) in text.utf16.enumerated() where unit == 0x0A { starts.append(offset + 1) }
        return starts
    }

    private func text(_ document: Document, from offset: Int, length: Int) -> String {
        let ns = document.currentText as NSString
        guard offset >= 0, offset + length <= ns.length else { return "<offset \(offset) is outside the text>" }
        return ns.substring(with: NSRange(location: offset, length: length))
    }

    // MARK: - The save converts the whole text

    /// Opens a file holding `onDisk`, runs `change` on its editor, saves, and returns the bytes.
    private func saved(_ name: String, onDisk: String, _ change: (EditorController) throws -> Void) throws -> [UInt8] {
        let controller = try editor(name, onDisk)
        try change(controller)
        try need(app.save(controller.document), "save returned false for \(name)")
        return Array(try Data(contentsOf: try XCTUnwrap(controller.document.url)))
    }

    /// Puts `raw` in the buffer as it is, past every conversion.
    private func fill(_ controller: EditorController, _ raw: String) throws {
        controller.textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: controller.utf16Length), with: raw)
        try need(units(controller.text) == units(raw), "the fixture's line endings did not reach the buffer")
    }

    func testSaveWritesOnlyTheDocumentsLineEnding() throws {
        // CRLF, a lone CR, a lone CR before a combining mark, and a lone CR directly before a
        // CRLF, which are two line endings and stay two.
        let raw = "a\r\nb\rc\r\u{0301}d\r\r\ne\n"
        for (name, onDisk, ending) in [("lf.txt", "x\n", "\n"), ("crlf.txt", "x\r\ny", "\r\n"), ("cr.txt", "x\ry", "\r")] {
            let bytes = try saved(name, onDisk: onDisk) { try fill($0, raw) }
            let expected = ["a", "b", "c", "\u{0301}d", "", "e", ""].joined(separator: ending)
            expect(bytes, Array(expected.utf8), "\(name) holds only its own line ending, one for each in the buffer")
        }

        // P2-21 at the file: a replacement that holds CRLF and a lone CR.
        let replaced = try saved("replaced.txt", onDisk: "one two one\n") { controller in
            find("two", replace: "x\r\ny\rz")
            controller.textView.setSelectedRange(NSRange(location: 4, length: 3))
            app.replaceCurrent()
            try need(units(controller.text) == units("one x\r\ny\rz one\n"), "Replace did not put the replacement in the buffer as typed")
        }
        expect(replaced, Array("one x\ny\nz one\n".utf8), "a replacement's line endings are saved as the document's")

        // P2-22 at the file: text inserted into the editor, here directly after a lone CR
        // already in the buffer. The CR and the inserted CRLF are two line endings.
        let inserted = try saved("inserted.txt", onDisk: "x\n") { controller in
            try fill(controller, "a\rb")
            controller.textView.insertText("\r\nX", replacementRange: NSRange(location: 2, length: 0))
            try need(units(controller.text) == units("a\r\r\nXb"), "insertText did not insert the text as given")
        }
        expect(inserted, Array("a\n\nXb".utf8), "inserted line endings are saved as the document's, each one kept")
    }

    func testSaveOfTextWithoutCarriageReturnsWritesItAsBefore() throws {
        for (name, onDisk, expected) in [("plain-lf.txt", "x\n", "a\n\u{0301}b\n\nc"), ("plain-crlf.txt", "x\r\ny", "a\r\n\u{0301}b\r\n\r\nc")] {
            let bytes = try saved(name, onDisk: onDisk) { try fill($0, "a\n\u{0301}b\n\nc") }
            expect(bytes, Array(expected.utf8), "\(name): LF text is saved with the document's line ending")
        }
    }

    // MARK: - P2-25: a draft that holds a carriage return

    func testADraftHoldingCarriageReturnsRestoresItsPositions() throws {
        let controller = try editor("draft.txt", "on disk\n")
        // As an earlier build stored it: the bookmark is the third line counted on LF, and
        // both it and the cursor are on "func f()".
        let draft = "a\r\n\u{0301}b\rc\nfunc f()"
        try need(lineStarts(draft) == [0, 3, 8], "the fixture's line table is not the one the test describes")
        // Lines 99 and -1 are not in the draft: a bookmark there points at nothing.
        let restored = try restoreDraft(of: controller, draft: draft, bookmarks: [2, 99, -1], cursor: 8)
        let text = restored.currentText
        try need(units(text) == units("a\n\u{0301}b\nc\nfunc f()"), "the draft was not restored as LF text")
        let editor = try XCTUnwrap(restored.controller)
        let starts = editor.lineStarts
        let lines = restored.lineMarkers.bookmarks.sorted().map { line in
            starts.indices.contains(line) ? self.text(restored, from: starts[line], length: 8) : "<line \(line) is outside the text>"
        }
        expect(lines, ["func f()"], "the bookmark is on the line it was saved on, and one on no line is gone")
        expect(self.text(restored, from: editor.caretOffset, length: 8), "func f()", "the editor's cursor is on the text it was saved on")
    }

    // MARK: - Controls: these pass before the fix too

    func testADraftWithoutCarriageReturnsRestoresItsPositions() throws {
        let controller = try editor("clean-draft.txt", "on disk\n")
        let draft = "a\nb\nfunc f()"
        let restored = try restoreDraft(of: controller, draft: draft, bookmarks: [2], cursor: 4)
        try need(units(restored.currentText) == units(draft), "the draft was not restored as written")
        expect(restored.lineMarkers.bookmarks.sorted(), [2], "the bookmark keeps its line")
        expect(try XCTUnwrap(restored.controller).caretOffset, 4, "the editor's cursor keeps its offset")
    }
}
