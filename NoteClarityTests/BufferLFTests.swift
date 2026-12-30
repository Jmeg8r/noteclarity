import XCTest
@testable import NoteClarity

/// The common ways into the editor buffer convert CRLF and CR to LF (P2-21, P2-22), a save
/// writes only the document's line ending whatever the buffer holds, and a draft that
/// holds a carriage return restores with its positions on the same text (P2-25).
///
/// `check-red.sh` runs this file against the source before the fix, so it uses only API
/// that source has. The two rules of `TextFidelityTests` hold here too:
/// - every assertion about behaviour goes through `expect`, which tags its message;
/// - everything a test merely needs goes through `need` or throws, so it can never be
///   counted as the behaviour failing.
final class BufferLFTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalFind: (query: String, replacement: String, options: SearchOptions, scope: NSRange?)!

    /// CRLF and a lone CR, each also directly before a combining mark.
    private static let dirty = "p\r\nq\rr\r\n\u{0301}s\r\u{0301}t"
    private static let clean = "p\nq\nr\n\u{0301}s\n\u{0301}t"

    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("nc-bufferlf-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let find = app.findState
        originalFind = (find.query, find.replacement, find.options, find.scopeRange)
    }

    override func tearDownWithError() throws {
        let find = app.findState
        find.query = originalFind.query
        find.replacement = originalFind.replacement
        find.options = originalFind.options
        find.scopeRange = originalFind.scope
        for document in app.documents where isInFolder(document.url) {
            document.isDirty = false
            app.requestClose(document)
        }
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
        try need(controller.text == text, "\(name) did not open with the test's text")
        return controller
    }

    /// The text arrived, whatever its line endings: the letters are all there, in order.
    private func arrived(_ letters: String, in controller: EditorController) -> Bool {
        controller.text.filter { $0.isLetter || $0.isNumber } == letters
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

    // MARK: - P2-21: Find and Replace

    func testReplaceLeavesNoCarriageReturnAndPutsTheCaretAfterTheBufferText() throws {
        let controller = try editor("replace.txt", "one two one\n")
        find("two", replace: "x\r\ny\rz")
        controller.textView.setSelectedRange(NSRange(location: 4, length: 3))
        app.replaceCurrent()
        try need(arrived("onexyzone", in: controller), "Replace did not put the replacement in the buffer")
        expect(units(controller.text), units("one x\ny\nz one\n"), "a literal replacement holds CRLF and CR as LF")
        expect(controller.caretOffset, 9, "the caret is after the replacement as the buffer holds it")

        controller.replaceAllUndoable("one two one\n")
        find("t(w)o", replace: "$1\r\n\u{0301}", regex: true)
        controller.textView.setSelectedRange(NSRange(location: 4, length: 3))
        app.replaceCurrent()
        try need(arrived("onewone", in: controller), "Replace did not expand the template into the buffer")
        expect(units(controller.text), units("one w\n\u{0301} one\n"), "a regex template holds CRLF as LF")
        expect(controller.caretOffset, 7, "the caret is after the expanded template as the buffer holds it")

        // A buffer that holds carriage returns: the two line endings stay two.
        controller.replaceAllUndoable("")
        controller.textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: "a\r\r\nb")
        try need(units(controller.text) == units("a\r\r\nb"), "the fixture's line endings did not reach the buffer")
        find("(\\r\\n)", replace: "$1", regex: true)
        controller.textView.setSelectedRange(NSRange(location: 2, length: 2))
        app.replaceCurrent()
        try need(arrived("ab", in: controller), "Replace lost text")
        expect(units(controller.text), units("a\n\nb"), "Replace keeps each line ending as one LF")
    }

    func testReplaceAllLeavesNoCarriageReturnAndKeepsItsScope() throws {
        let controller = try editor("replace-all.txt", "a-b-c-d\nrest-here")
        find("-", replace: "N\r\n", scope: NSRange(location: 0, length: 7))
        app.replaceAll()
        try need(arrived("aNbNcNdresthere", in: controller), "Replace All did not put the replacement in the buffer")
        expect(units(controller.text), units("aN\nbN\ncN\nd\nrest-here"), "Replace All holds CRLF as LF, inside the scope only")
        expect(app.findState.scopeRange, NSRange(location: 0, length: 10), "the scope covers exactly the replaced text")

        controller.replaceAllUndoable("a-b")
        find("-", replace: "M\r")
        app.replaceAll()
        try need(arrived("aMb", in: controller), "Replace All did not put the replacement in the buffer")
        expect(units(controller.text), units("aM\nb"), "Replace All holds a lone CR as LF")

        // A regex template in a scope that does not start at 0 and changes length.
        controller.replaceAllUndoable("xx a-b-c yy\n")
        find("(-)", replace: "$1Z\r\n\r", regex: true, scope: NSRange(location: 3, length: 5))
        app.replaceAll()
        try need(arrived("xxaZbZcyy", in: controller), "Replace All did not expand the template into the buffer")
        expect(units(controller.text), units("xx a-Z\n\nb-Z\n\nc yy\n"), "a template holds CRLF and CR as LF, and text outside the scope is untouched")
        expect(app.findState.scopeRange, NSRange(location: 3, length: 11), "the scope covers exactly the expanded text")

        // A CRLF already in the buffer, written past the editor's own functions. The X is
        // outside the selection and must stay outside the scope after a replacement.
        controller.replaceAllUndoable("")
        controller.textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: "a\r\nbX")
        try need(units(controller.text) == units("a\r\nbX"), "the fixture's CRLF did not reach the buffer")
        find("a", replace: "c", scope: NSRange(location: 0, length: 4))
        app.replaceAll()
        try need(arrived("cbX", in: controller), "Replace All did not put the replacement in the buffer")
        expect(app.findState.scopeRange, NSRange(location: 0, length: 3), "the scope covers exactly the converted text")
        find("X", replace: "Y", scope: app.findState.scopeRange)
        app.replaceAll()
        expect(units(controller.text), units("c\nbX"), "a second Replace All does not reach text outside the selection")

        // Replacing a line ending with itself keeps the number of line endings, also when
        // the buffer holds carriage returns: two here, then one.
        for (raw, pattern, kept) in [("a\r\r\nb", "(\\r\\n)", "a\n\nb"), ("a\r\nb", "(\\r)", "a\nb")] {
            controller.replaceAllUndoable("")
            controller.textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: raw)
            try need(units(controller.text) == units(raw), "the fixture's line endings did not reach the buffer")
            find(pattern, replace: "$1", regex: true)
            app.replaceAll()
            try need(arrived("ab", in: controller), "Replace All lost text")
            expect(units(controller.text), units(kept), "Replace All keeps each line ending as one LF")
        }
    }

    // MARK: - P2-22: text inserted directly

    func testTextInsertedIntoTheEditorHoldsNoCarriageReturn() throws {
        let controller = try editor("typed.txt", "0")
        controller.textView.insertText(Self.dirty, replacementRange: NSRange(location: 0, length: 0))
        try need(arrived("pqrst0", in: controller), "insertText did not insert the text")
        expect(units(controller.text), units(Self.clean + "0"), "text inserted into the editor holds CRLF and CR as LF")

        // An input method: text in progress, with the caret after its line ending, then the commit.
        controller.replaceAllUndoable("abcDEFghi")
        let view = controller.textView
        view.setSelectedRange(NSRange(location: 3, length: 3))
        view.setMarkedText("A\r\nB", selectedRange: NSRange(location: 3, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        try need(view.hasMarkedText(), "the text in progress was committed at once")
        try need(arrived("abcABghi", in: controller), "the text in progress did not replace the selection")
        expect(units(controller.text), units("abcA\nBghi"), "an input method's text in progress holds CRLF as LF")
        expect(view.selectedRange(), NSRange(location: 5, length: 0), "the caret in the text in progress is after its line ending")
        view.setMarkedText(NSAttributedString(string: "C\rD"), selectedRange: NSRange(location: 2, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        try need(view.hasMarkedText() && arrived("abcCDghi", in: controller), "the attributed text in progress did not replace the earlier one")
        expect(units(controller.text), units("abcC\nDghi"), "attributed text in progress holds a lone CR as LF")
        view.insertText("Z\r\nY", replacementRange: NSRange(location: NSNotFound, length: 0))
        try need(!view.hasMarkedText(), "the commit left text in progress")
        try need(arrived("abcZYghi", in: controller), "the commit did not replace the text in progress once")
        expect(units(controller.text), units("abcZ\nYghi"), "an input method's committed text holds CRLF as LF, once")
    }

    func testTextReadFromAPasteboardHoldsNoCarriageReturn() throws {
        let controller = try editor("dropped.txt", "0")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("nc-bufferlf-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        try need(pasteboard.setString(Self.dirty, forType: .string), "could not fill the test's pasteboard")
        controller.textView.setSelectedRange(NSRange(location: 0, length: 0))
        try need(controller.textView.readSelection(from: pasteboard, type: .string), "the editor refused the pasteboard")
        try need(arrived("pqrst0", in: controller), "the pasteboard's text did not reach the buffer")
        expect(units(controller.text), units(Self.clean + "0"), "text read from a pasteboard holds CRLF and CR as LF")

        // Two selections: AppKit puts the text in the first and empties the second. Text
        // between them is not selected and must stay, whether the text grows or shrinks.
        for (text, letters, result) in [("A\r\nB\r\nC\r\nD", "ABCDDEF", "A\nB\nC\nD DEF "), ("Q\r\n", "QDEF", "Q\n DEF ")] {
            controller.replaceAllUndoable("abc DEF abc")
            controller.textView.selectedRanges = [NSRange(location: 0, length: 3), NSRange(location: 8, length: 3)]
                .map { NSValue(range: $0) }
            try need(controller.textView.selectedRanges.count == 2, "the editor did not take two selections")
            pasteboard.clearContents()
            try need(pasteboard.setString(text, forType: .string), "could not fill the test's pasteboard")
            try need(controller.textView.readSelection(from: pasteboard, type: .string), "the editor refused the pasteboard")
            try need(arrived(letters, in: controller), "text beside the selections was lost, or the pasteboard's text did not arrive")
            expect(units(controller.text), units(result), "text read over two selections holds CRLF as LF")
        }

        // AppKit's own read, which picks the pasteboard type itself.
        controller.replaceAllUndoable("0")
        controller.textView.setSelectedRange(NSRange(location: 0, length: 0))
        pasteboard.clearContents()
        try need(pasteboard.setString(Self.dirty, forType: .string), "could not fill the test's pasteboard")
        try need(controller.textView.readSelection(from: pasteboard), "the editor refused the pasteboard")
        try need(arrived("pqrst0", in: controller), "the pasteboard's text did not reach the buffer")
        expect(units(controller.text), units(Self.clean + "0"), "text AppKit reads with a type of its own choosing holds CRLF and CR as LF")
    }

    // MARK: - The functions that write the buffer directly

    func testProgrammaticTextHoldsNoCarriageReturn() throws {
        let controller = try editor("programmatic.txt", "0")
        controller.setTextProgrammatic(Self.dirty)
        try need(arrived("pqrst", in: controller), "setTextProgrammatic did not set the text")
        expect(units(controller.text), units(Self.clean), "setTextProgrammatic holds CRLF and CR as LF")

        let document = Document(url: nil, text: "", encoding: .utf8, lineEnding: .lf, language: .plaintext, id: UUID())
        let fresh = EditorController(document: document, initialText: Self.dirty)
        try need(arrived("pqrst", in: fresh), "a new editor did not take its initial text")
        expect(units(fresh.text), units(Self.clean), "a new editor's initial text holds CRLF and CR as LF")
    }

    func testAnUndoableReplacementHoldsNoCarriageReturn() throws {
        let controller = try editor("undoable.txt", "0")
        controller.replaceRangeUndoable(NSRange(location: 0, length: 0), with: Self.dirty)
        try need(arrived("pqrst0", in: controller), "replaceRangeUndoable did not insert the text")
        expect(units(controller.text), units(Self.clean + "0"), "replaceRangeUndoable holds CRLF and CR as LF")
        let undo = try XCTUnwrap(controller.textView.undoManager)
        undo.undo()
        try need(units(controller.text) == units("0"), "undo did not restore the text before the replacement")
        undo.redo()
        expect(units(controller.text), units(Self.clean + "0"), "redo puts the converted text back")

        // A buffer that already holds carriage returns is converted before the replacement,
        // with the bookmark and the range of the replacement on the same text, as one undo group.
        let raw = "a\r\n\u{0301}b\rc\nfunc f()"
        controller.replaceAllUndoable("")
        controller.textView.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 0), with: raw)
        try need(units(controller.text) == units(raw), "the fixture's line endings did not reach the buffer")
        controller.document.lineMarkers.bookmarks = [2]
        controller.replaceRangeUndoable(NSRange(location: 8, length: 4), with: "FUNC")
        try need(arrived("abcFUNCf", in: controller), "the replacement did not happen")
        expect(units(controller.text), units("a\n\u{0301}b\nc\nFUNC f()"), "the buffer is converted and the replacement is on the text it named")
        expect(controller.document.lineMarkers.bookmarks.sorted(), [3], "the bookmark is on the line it was on")
        // Everything in this test is one run-loop turn, which the undo manager would undo as
        // a whole, so this undoes the last group inside it: the conversion with the replacement.
        undo.undoNestedGroup()
        expect(units(controller.text), units(raw), "the conversion and the replacement are one undo group")
        controller.replaceAllUndoable(Self.dirty)
        try need(arrived("pqrst", in: controller), "replaceAllUndoable did not set the text")
        expect(units(controller.text), units(Self.clean), "replaceAllUndoable holds CRLF and CR as LF")
    }

    // MARK: - The save converts what is left

    func testSaveWritesOnlyTheDocumentsLineEnding() throws {
        for (name, onDisk, expected) in [("save-lf.txt", "x\n", "a\nb\nc\n\u{0301}d\n"),
                                         ("save-crlf.txt", "x\r\ny", "a\r\nb\r\nc\r\n\u{0301}d\r\n")] {
            let url = folder.appendingPathComponent(name)
            try Data(onDisk.utf8).write(to: url)
            app.open(urls: [url])
            let deadline = Date().addingTimeInterval(10)
            while !same(app.activeDocument?.url, url), Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            let document = try XCTUnwrap(app.activeDocument)
            try need(same(document.url, url), "could not open \(name)")
            let controller = try XCTUnwrap(document.controller)
            // Written past every conversion, as an AppKit entry point the editor does not
            // convert would: CRLF, a lone CR, and a lone CR before a combining mark.
            let raw = "a\r\nb\rc\r\u{0301}d\n"
            let all = NSRange(location: 0, length: controller.utf16Length)
            controller.textView.textStorage?.replaceCharacters(in: all, with: raw)
            try need(units(controller.text) == units(raw), "the fixture's line endings did not reach the buffer")
            try need(app.save(document), "save returned false for \(name)")
            expect(Array(try Data(contentsOf: url)), Array(expected.utf8), "\(name) holds only its own line ending")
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

    func testTextWithoutCarriageReturnsIsInsertedUnchanged() throws {
        let controller = try editor("plain.txt", "one two\n")
        controller.textView.insertText("x\ny", replacementRange: NSRange(location: 0, length: 0))
        expect(units(controller.text), units("x\nyone two\n"), "LF text is inserted as it is")
        controller.replaceRangeUndoable(NSRange(location: 0, length: 3), with: "\n\u{0301}")
        expect(units(controller.text), units("\n\u{0301}one two\n"), "an LF before a combining mark stays one LF")
        find("two", replace: "2\n")
        controller.textView.setSelectedRange(NSRange(location: 6, length: 3))
        app.replaceCurrent()
        expect(units(controller.text), units("\n\u{0301}one 2\n\n"), "an LF replacement is inserted as it is")
        expect(controller.caretOffset, 8, "the caret is after the replacement")
    }

    func testUndoAfterAConvertedInsertRestoresTheTextBefore() throws {
        let controller = try editor("undo.txt", "base")
        let undo = try XCTUnwrap(controller.textView.undoManager)
        controller.replaceRangeUndoable(NSRange(location: 0, length: 0), with: "u\r\nv")
        try need(arrived("uvbase", in: controller), "the replacement to undo did not happen")
        undo.undo()
        expect(units(controller.text), units("base"), "undo restores the text before the insert")

        controller.replaceRangeUndoable(NSRange(location: 0, length: 0), with: "w\nx")
        undo.undo()
        expect(units(controller.text), units("base"), "undo restores the text before an LF insert")
        undo.redo()
        expect(units(controller.text), units("w\nxbase"), "redo puts the LF insert back")
    }

    func testOverwriteModeStillReplacesOneCharacter() throws {
        let controller = try editor("overwrite.txt", "abc\ndef")
        let view = try XCTUnwrap(controller.textView as? CodeTextView)
        view.overwriteMode = true
        defer { view.overwriteMode = false }
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        expect(units(controller.text), units("Xbc\ndef"), "overwrite mode replaces the character under the caret")
        view.setSelectedRange(NSRange(location: 3, length: 0))
        view.insertText("Y", replacementRange: NSRange(location: NSNotFound, length: 0))
        expect(units(controller.text), units("XbcY\ndef"), "overwrite mode never replaces the line break")
    }

    func testADraftWithoutCarriageReturnsRestoresItsPositions() throws {
        let controller = try editor("clean-draft.txt", "on disk\n")
        let draft = "a\nb\nfunc f()"
        let restored = try restoreDraft(of: controller, draft: draft, bookmarks: [2], cursor: 4)
        try need(units(restored.currentText) == units(draft), "the draft was not restored as written")
        expect(restored.lineMarkers.bookmarks.sorted(), [2], "the bookmark keeps its line")
        expect(try XCTUnwrap(restored.controller).caretOffset, 4, "the editor's cursor keeps its offset")
    }
}
