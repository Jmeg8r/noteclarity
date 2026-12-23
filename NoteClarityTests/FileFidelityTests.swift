import XCTest
@testable import NoteClarity

/// Saving and replacing must not change anything the user did not ask to change.
final class FileFidelityTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalConfirm: ((Document) -> Bool)!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("nc-fidelity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        originalConfirm = app.confirmMixedEndingsSave
    }

    override func tearDownWithError() throws {
        app.confirmMixedEndingsSave = originalConfirm
        for document in app.documents where document.url?.path.contains("nc-fidelity-") == true {
            document.isDirty = false
            app.requestClose(document)
        }
        try FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func link(_ name: String, to target: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: target)
        return url
    }

    private func open(_ url: URL) throws -> Document {
        app.open(urls: [url])
        let deadline = Date().addingTimeInterval(10)
        while app.activeDocument?.url?.lastPathComponent != url.lastPathComponent, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let document = try XCTUnwrap(app.activeDocument)
        XCTAssertEqual(document.url?.lastPathComponent, url.lastPathComponent)
        return document
    }

    private func edit(_ document: Document, to text: String) throws {
        try XCTUnwrap(document.controller).replaceAllUndoable(text)
    }

    private func bytes(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
    private func isLink(_ url: URL) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil }

    // MARK: P2-01 links and metadata

    func testSavingThroughASymlinkUpdatesTheRealFileAndKeepsTheLink() throws {
        let real = try file("real.txt", "old")
        let link = try link("link.txt", to: "real.txt")
        let document = try open(link)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(real), "new")
        XCTAssertTrue(isLink(link))
    }

    func testSavingThroughALinkWhoseTargetIsGoneRecreatesTheTarget() throws {
        let real = try file("real.txt", "old")
        let link = try link("link.txt", to: "real.txt")
        let document = try open(link)
        try FileManager.default.removeItem(at: real)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertTrue(isLink(link))
        XCTAssertEqual(try? bytes(real), "new")
    }

    func testSavingAHardLinkedFileUpdatesBothNames() throws {
        let first = try file("first.txt", "old")
        let second = folder.appendingPathComponent("second.txt")
        try FileManager.default.linkItem(at: first, to: second)
        let document = try open(first)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(first), "new")
        XCTAssertEqual(try bytes(second), "new")
    }

    func testSavingKeepsExtendedAttributesAndPermissions() throws {
        let url = try file("tagged.txt", "old")
        XCTAssertEqual(setxattr(url.path, "com.example.tag", "v", 1, 0, 0), 0)
        XCTAssertEqual(chmod(url.path, 0o640), 0)
        let document = try open(url)
        try edit(document, to: "new")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "new")
        XCTAssertEqual(getxattr(url.path, "com.example.tag", nil, 0, 0, 0), 1)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o640)
    }

    func testOpeningALinkAndItsTargetGivesOneTab() throws {
        let real = try file("real.txt", "text")
        let link = try link("link.txt", to: "real.txt")
        let document = try open(real)
        app.open(urls: [link])
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(app.documents.filter { $0.url?.path.contains("nc-fidelity-") == true }.count, 1)
        XCTAssertEqual(app.activeDocument?.id, document.id)
    }

    // MARK: P2-02 mixed line endings

    func testDecliningTheMixedEndingsPromptLeavesTheFileUntouched() throws {
        let original = "a\r\nb\r\nc\nd\n"
        let url = try file("mixed.txt", original)
        let document = try open(url)
        XCTAssertTrue(document.hasMixedLineEndings)
        app.confirmMixedEndingsSave = { _ in false }
        XCTAssertFalse(app.save(document))
        XCTAssertEqual(try bytes(url), original)
    }

    func testAcceptingTheMixedEndingsPromptConvertsAndAsksOnlyOnce() throws {
        let url = try file("mixed.txt", "a\r\nb\r\nc\nd\n")
        let document = try open(url)
        var asked = 0
        app.confirmMixedEndingsSave = { _ in asked += 1; return true }
        XCTAssertTrue(app.save(document))
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "a\r\nb\r\nc\r\nd\r\n")
        XCTAssertEqual(asked, 1)
        XCTAssertFalse(document.hasMixedLineEndings)
    }

    func testChoosingAnEndingInTheMenuSettlesAMixedFileWithoutAPrompt() throws {
        let url = try file("mixed.txt", "a\r\nb\r\nc\nd\n")
        let document = try open(url)
        app.confirmMixedEndingsSave = { _ in XCTFail("should not ask"); return false }
        app.setLineEnding(.crlf)
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try bytes(url), "a\r\nb\r\nc\r\nd\r\n")
    }

    func testUniformFilesNeverPrompt() throws {
        app.confirmMixedEndingsSave = { _ in XCTFail("should not ask"); return false }
        for (name, text) in [("lf.txt", "a\nb\n"), ("crlf.txt", "a\r\nb\r\n"), ("cr.txt", "a\rb\r"), ("none.txt", "a")] {
            let url = try file(name, text)
            let document = try open(url)
            XCTAssertFalse(document.hasMixedLineEndings, name)
            XCTAssertTrue(app.save(document), name)
            XCTAssertEqual(try bytes(url), text, name)
        }
    }

    // MARK: P2-03 find in selection

    private func scoped(_ text: String, _ selection: NSRange, find: String, replace: String) throws -> EditorController {
        let document = try open(try file("scope-\(UUID().uuidString).txt", text))
        let editor = try XCTUnwrap(document.controller)
        editor.textView.setSelectedRange(selection)
        app.setFindInSelection(true)
        app.findState.query = find
        app.findState.replacement = replace
        editor.textView.setSelectedRange(NSRange(location: selection.location, length: 0))
        return editor
    }

    func testRepeatedReplaceStaysInsideTheSelection() throws {
        let editor = try scoped("aaaa aaaa", NSRange(location: 0, length: 4), find: "a", replace: "")
        app.findNext()
        for _ in 0..<8 { app.replaceCurrent() }
        XCTAssertEqual(editor.text, " aaaa")
    }

    func testRepeatedReplaceWithLongerTextReachesTheWholeSelection() throws {
        let editor = try scoped("a a a a", NSRange(location: 0, length: 5), find: "a", replace: "long")
        app.findNext()
        for _ in 0..<3 { app.replaceCurrent() }
        XCTAssertEqual(editor.text, "long long long a")
    }

    /// Scope is characters 10..<20 throughout.
    func testScopeAdjustmentAtEveryEdge() {
        let cases: [(name: String, edited: NSRange, delta: Int, expected: NSRange)] = [
            ("insert before", NSRange(location: 2, length: 3), 3, NSRange(location: 13, length: 10)),
            ("insert at start edge", NSRange(location: 10, length: 3), 3, NSRange(location: 13, length: 10)),
            ("insert inside", NSRange(location: 15, length: 3), 3, NSRange(location: 10, length: 13)),
            ("insert at end edge", NSRange(location: 20, length: 3), 3, NSRange(location: 10, length: 10)),
            ("edit after", NSRange(location: 25, length: 0), -2, NSRange(location: 10, length: 10)),
            ("replace first character", NSRange(location: 10, length: 4), 3, NSRange(location: 10, length: 13)),
            ("delete everything inside", NSRange(location: 10, length: 0), -10, NSRange(location: 10, length: 0)),
            ("replace 8..<12 with 1", NSRange(location: 8, length: 1), -3, NSRange(location: 9, length: 8)),
            ("replace 18..<22 with 1", NSRange(location: 18, length: 1), -3, NSRange(location: 10, length: 8)),
            ("replace 5..<25 with 4", NSRange(location: 5, length: 4), -16, NSRange(location: 9, length: 0)),
        ]
        for c in cases {
            XCTAssertEqual(SearchEngine.adjustScope(NSRange(location: 10, length: 10), editedRange: c.edited, delta: c.delta),
                           c.expected, c.name)
        }
    }

    func testTypingBeforeTheSelectionMovesTheScopeWithItsText() throws {
        let editor = try scoped("x aa aa", NSRange(location: 2, length: 2), find: "a", replace: "b")
        editor.replaceRangeUndoable(NSRange(location: 0, length: 0), with: "123")
        app.replaceAll()
        XCTAssertEqual(editor.text, "123x bb aa")
    }
}
