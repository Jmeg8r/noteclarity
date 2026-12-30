import JavaScriptCore
import XCTest
@testable import NoteClarity

/// Text a plugin writes, and a UTF-16 file's byte-order mark, must not change the bytes a
/// save writes (P2-06, P2-07). Every test here uses only API that exists before the fix,
/// so `check-red.sh` can run this file against that source: a BOM-less encoding is taken
/// from what `FileEncoding.decode` returns for BOM-less bytes, never named.
final class TextFidelityTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalConfirm: ((Document) -> Bool)!
    private var originalAskReload: ((Document, Bool) -> Bool)!
    private var instance: PluginInstance?

    private static let sample = "first line\nsecond line\n"
    private static let storedValues = ["utf8", "utf8bom", "utf16le", "utf16be", "latin1"]

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("nc-textfidelity-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        originalConfirm = app.confirmMixedEndingsSave
        originalAskReload = app.askReload
    }

    override func tearDownWithError() throws {
        instance?.unload()
        instance = nil
        app.confirmMixedEndingsSave = originalConfirm
        app.askReload = originalAskReload
        for document in app.documents where isInFolder(document.url) {
            document.isDirty = false
            app.requestClose(document)
        }
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: - Helpers

    private func isInFolder(_ url: URL?) -> Bool {
        url?.resolvingSymlinksInPath().deletingLastPathComponent() == folder
    }

    private func same(_ a: URL?, _ b: URL) -> Bool {
        a?.resolvingSymlinksInPath() == b.resolvingSymlinksInPath()
    }

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func utf16(_ text: String, bigEndian: Bool, mark: Bool) -> Data {
        let body = text.data(using: bigEndian ? .utf16BigEndian : .utf16LittleEndian) ?? Data()
        return mark ? Data(bigEndian ? [0xFE, 0xFF] : [0xFF, 0xFE]) + body : body
    }

    /// The encoding the app gives a UTF-16 file with no mark.
    private func unmarkedEncoding(bigEndian: Bool) -> FileEncoding {
        FileEncoding.decode(utf16(Self.sample, bigEndian: bigEndian, mark: false)).encoding
    }

    private func unmarkedStoredValue(bigEndian: Bool) -> String { bigEndian ? "utf16beNoBOM" : "utf16leNoBOM" }

    private func open(_ url: URL) throws -> Document {
        app.open(urls: [url])
        let deadline = Date().addingTimeInterval(10)
        while !same(app.activeDocument?.url, url), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let document = app.activeDocument, same(document.url, url) else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        return document
    }

    private func edit(_ document: Document, to text: String) throws {
        try XCTUnwrap(document.controller).replaceAllUndoable(text)
    }

    /// A plugin allowed to write to the editor, attached to the app's own plugin host.
    private func writingPlugin() throws -> JSContext {
        let main = folder.appendingPathComponent("main.js")
        try "".write(to: main, atomically: true, encoding: .utf8)
        let manifest = PluginManifest(id: "nc.fixture.\(UUID().uuidString)", name: "Fixture", version: "1",
                                      apiVersion: "1.0", author: nil, description: nil, main: "main.js",
                                      permissions: ["editor.write"], contributes: nil)
        let plugin = PluginInstance(manifest: manifest, directory: folder, mainURL: main,
                                    granted: ["editor.write"], manager: app.plugins)
        try plugin.load()
        instance = plugin
        return try XCTUnwrap(plugin.context)
    }

    private var sessionURL: URL { AppState.supportDirectory.appendingPathComponent("session.json") }

    /// Saves the session, keeps only the tabs for `urls` in it, closes them and restores.
    /// Returns the kept entries in the order of `urls`.
    private func restore(_ urls: [URL]) throws -> [[String: Any]] {
        app.saveSession()
        var session = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
        let all = try XCTUnwrap(session["docs"] as? [[String: Any]])
        let entries = urls.compactMap { url in
            all.first { same(($0["path"] as? String).map { URL(fileURLWithPath: $0) }, url) }
        }
        XCTAssertEqual(entries.count, urls.count)
        session["docs"] = entries
        session["activeIndex"] = 0
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        for document in app.documents where urls.contains(where: { same(document.url, $0) }) {
            document.isDirty = false
            app.requestClose(document)
        }
        app.restoreSession()
        return entries
    }

    private func restored(_ url: URL) throws -> Document {
        try XCTUnwrap(app.documents.last { same($0.url, url) })
    }

    // MARK: - P2-06: plugin text

    func testPluginWritesLeaveNoCarriageReturnInTheBuffer() throws {
        let document = try open(try file("plugin.txt", Data("0123456789".utf8)))
        let controller = try XCTUnwrap(document.controller)
        let context = try writingPlugin()

        context.evaluateScript("noteclarity.editor.setText('a\\r\\nb\\rc\\n')")
        XCTAssertEqual(controller.text, "a\nb\nc\n")

        controller.textView.setSelectedRange(NSRange(location: 0, length: 1))
        context.evaluateScript("noteclarity.editor.replaceSelection('x\\r\\ny\\rz')")
        XCTAssertEqual(controller.text, "x\ny\nz\nb\nc\n")
        XCTAssertFalse(controller.text.utf16.contains(13))

        context.evaluateScript("noteclarity.editor.setText('one')")
        context.evaluateScript("noteclarity.editor.insertAt(0, 'p\\r\\nq\\r')")
        XCTAssertEqual(controller.text, "p\nq\none")

        // A combining mark after the line ending must not hide it from the conversion.
        for (script, call) in [("setText('x\\r\\n\\u0301y')", "CRLF"), ("setText('x\\r\\u0301y')", "CR")] {
            context.evaluateScript("noteclarity.editor.\(script)")
            XCTAssertEqual(Array(controller.text.utf16), [120, 10, 769, 121], call)
        }
    }

    func testReplaceSelectionPutsTheCaretAfterTheNormalizedText() throws {
        let document = try open(try file("caret.txt", Data("0123456789".utf8)))
        let controller = try XCTUnwrap(document.controller)
        let context = try writingPlugin()
        controller.textView.setSelectedRange(NSRange(location: 2, length: 3))

        // Six UTF-16 units arrive (a surrogate pair, CR, LF, y, z); five are inserted.
        context.evaluateScript("noteclarity.editor.replaceSelection('\\uD83D\\uDE00\\r\\nyz')")

        XCTAssertEqual(controller.text, "01\u{1F600}\nyz56789")
        XCTAssertEqual(controller.caretOffset, 7)
    }

    func testSaveAfterPluginInsertWritesOnlyTheDocumentsLineEnding() throws {
        let url = try file("crlf.txt", Data("a\r\nb\r\n".utf8))
        let document = try open(url)
        XCTAssertEqual(document.lineEnding, .crlf)
        let context = try writingPlugin()

        context.evaluateScript("noteclarity.editor.insertAt(0, 'x\\r\\ny\\r\\n')")

        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try Data(contentsOf: url), Data("x\r\ny\r\na\r\nb\r\n".utf8))

        // The same with a combining mark straight after a line ending.
        context.evaluateScript("noteclarity.editor.setText('x\\r\\n\\u0301y\\n')")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(Array(try Data(contentsOf: url)), [120, 13, 10, 0xCC, 0x81, 121, 13, 10])
    }

    // MARK: - P2-07: byte-order mark

    func testBOMlessUTF16DecodesAndEncodesToTheSameBytes() {
        for bigEndian in [false, true] {
            let data = utf16(Self.sample, bigEndian: bigEndian, mark: false)
            let decoded = FileEncoding.decode(data)
            XCTAssertEqual(decoded.text, Self.sample)
            XCTAssertEqual(decoded.encoding.encodeExact(decoded.text), data, bigEndian ? "BE" : "LE")
        }
    }

    private func assertSavesKeepTheForm(mark: Bool, prefix: String) throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let data = utf16(Self.sample, bigEndian: bigEndian, mark: mark)
            let url = try file("\(prefix)-\(name).txt", data)
            let document = try open(url)
            XCTAssertTrue(app.save(document))
            XCTAssertEqual(try Data(contentsOf: url), data, "unedited \(name)")
            // An edited save shows the write ran and still keeps the form.
            let longer = Self.sample + "third line\n"
            try edit(document, to: longer)
            XCTAssertTrue(app.save(document))
            XCTAssertEqual(try Data(contentsOf: url), utf16(longer, bigEndian: bigEndian, mark: mark), "edited \(name)")
        }
    }

    func testBOMlessUTF16FilesSaveWithoutGainingAMark() throws {
        try assertSavesKeepTheForm(mark: false, prefix: "plain")
    }

    func testUTF16FilesWithAMarkKeepItOnSave() throws {
        try assertSavesKeepTheForm(mark: true, prefix: "marked")
    }

    func testBOMlessUTF16EncodingSurvivesReloadSessionAndSaveAs() throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let stored = unmarkedStoredValue(bigEndian: bigEndian)
            let url = try file("survives-\(name).txt", utf16(Self.sample, bigEndian: bigEndian, mark: false))
            var document = try open(url)
            XCTAssertEqual(document.encoding.rawValue, stored, "open \(name)")

            // Reload after an outside edit that keeps the file BOM-less.
            let longer = Self.sample + "third line\n"
            let edited = utf16(longer, bigEndian: bigEndian, mark: false)
            try edited.write(to: url)
            app.askReload = { _, _ in true }
            app.recheckAllDocumentsForExternalChanges()
            XCTAssertEqual(document.currentText, longer, "reload \(name)")
            XCTAssertEqual(document.encoding.rawValue, stored, "reload \(name)")

            // Session save and restore of the clean tab.
            let entries = try restore([url])
            XCTAssertEqual(entries.first?["noBOM"] as? Bool, true, "session entry \(name)")
            document = try restored(url)
            XCTAssertEqual(document.currentText, longer, "restore \(name)")
            XCTAssertEqual(document.encoding.rawValue, stored, "restore \(name)")

            // Save As to a new name writes no mark.
            let copy = folder.appendingPathComponent("survives-\(name)-copy.txt")
            XCTAssertTrue(app.saveAs(document, to: copy))
            XCTAssertEqual(try Data(contentsOf: copy), edited, "save as \(name)")
        }
    }

    func testChoosingAUTF16FormDecidesWhetherTheSaveWritesAMark() throws {
        let marked = utf16(Self.sample, bigEndian: false, mark: true)
        let unmarked = utf16(Self.sample, bigEndian: false, mark: false)
        let url = try file("choose.txt", marked)
        let document = try open(url)
        XCTAssertEqual(document.encoding, .utf16le)

        app.setEncoding(unmarkedEncoding(bigEndian: false))
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try Data(contentsOf: url), unmarked)

        app.setEncoding(.utf16le)
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try Data(contentsOf: url), marked)

        // Choosing the BOM-less form for text that could not be read back as it: the
        // save keeps the mark, the document says so, and so does a message.
        try edit(document, to: "\u{4F60}\u{597D}")
        app.setEncoding(unmarkedEncoding(bigEndian: false))
        XCTAssertEqual(document.encoding.rawValue, "utf16leNoBOM")
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try Data(contentsOf: url), utf16("\u{4F60}\u{597D}", bigEndian: false, mark: true))
        XCTAssertEqual(document.encoding, .utf16le)
        XCTAssertTrue(app.toasts.contains { $0.text.contains("byte-order mark") && $0.text.contains("UTF-16 LE (no BOM)") })
    }

    func testABOMlessFileThatCouldNotBeRecognisedIsSavedWithAMark() throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            // Four Latin letters give the detector its zero bytes; the two CJK characters have none.
            let url = try file("cjk-\(name).txt", utf16("abcd\u{4F60}\u{597D}", bigEndian: bigEndian, mark: false))
            let document = try open(url)
            XCTAssertEqual(document.currentText, "abcd\u{4F60}\u{597D}", name)

            try edit(document, to: "\u{4F60}\u{597D}")
            XCTAssertTrue(app.save(document))

            let written = try Data(contentsOf: url)
            XCTAssertEqual(written, utf16("\u{4F60}\u{597D}", bigEndian: bigEndian, mark: true), name)
            let marked = bigEndian ? "utf16be" : "utf16le"
            XCTAssertEqual(document.encoding.rawValue, marked, name)
            // The app reads its own file back as what it wrote.
            app.askReload = { _, _ in true }
            app.reloadActiveFromDisk()
            XCTAssertEqual(document.currentText, "\u{4F60}\u{597D}", "reload \(name)")
            XCTAssertEqual(document.encoding.rawValue, marked, "reload \(name)")

            // An emptied document is the mark alone, so the encoding is still there to read.
            try edit(document, to: "")
            XCTAssertTrue(app.save(document))
            XCTAssertEqual(try Data(contentsOf: url), utf16("", bigEndian: bigEndian, mark: true), "empty \(name)")
            app.reloadActiveFromDisk()
            XCTAssertEqual(document.encoding.rawValue, marked, "empty reload \(name)")
            try edit(document, to: "ab")
            XCTAssertTrue(app.save(document))
            XCTAssertEqual(try Data(contentsOf: url), utf16("ab", bigEndian: bigEndian, mark: true), "after empty \(name)")
        }
    }

    // MARK: - Names, stored values and the session file

    func testUTF16EntriesHaveTheNamesInTheSpec() {
        XCTAssertEqual(FileEncoding.utf16le.displayName, "UTF-16 LE BOM")
        XCTAssertEqual(FileEncoding.utf16be.displayName, "UTF-16 BE BOM")
        XCTAssertEqual(unmarkedEncoding(bigEndian: false).displayName, "UTF-16 LE (no BOM)")
        XCTAssertEqual(unmarkedEncoding(bigEndian: true).displayName, "UTF-16 BE (no BOM)")
    }

    func testStoredEncodingValuesKeepTheirMeaning() throws {
        let expected: [(String, [UInt8])] = [
            ("utf8", [0x61]),
            ("utf8bom", [0xEF, 0xBB, 0xBF, 0x61]),
            ("utf16le", [0xFF, 0xFE, 0x61, 0x00]),
            ("utf16be", [0xFE, 0xFF, 0x00, 0x61]),
            ("latin1", [0x61]),
        ]
        XCTAssertEqual(expected.map(\.0), Self.storedValues)
        for (storedValue, bytes) in expected {
            let encoding = try XCTUnwrap(FileEncoding(rawValue: storedValue), storedValue)
            XCTAssertEqual(encoding.encodeExact("a"), Data(bytes), storedValue)
        }
        // Latin-1 and UTF-8 differ once the text leaves ASCII.
        XCTAssertEqual(FileEncoding(rawValue: "latin1")?.encodeExact("\u{E9}"), Data([0xE9]))
        XCTAssertEqual(FileEncoding(rawValue: "utf8")?.encodeExact("\u{E9}"), Data([0xC3, 0xA9]))
    }

    func testASessionRestoresEveryStoredEncoding() throws {
        let files: [(String, Data)] = [
            ("utf8", Data(Self.sample.utf8)),
            ("utf8bom", Data([0xEF, 0xBB, 0xBF]) + Data(Self.sample.utf8)),
            ("utf16le", utf16(Self.sample, bigEndian: false, mark: true)),
            ("utf16be", utf16(Self.sample, bigEndian: true, mark: true)),
            ("latin1", Data([0x63, 0x61, 0x66, 0xE9, 0x0A])),
        ]
        var urls: [URL] = []
        for (storedValue, data) in files {
            let url = try file("s-\(storedValue).txt", data)
            let document = try open(url)
            XCTAssertEqual(document.encoding.rawValue, storedValue)
            // An unsaved draft: its encoding comes back from the session entry, not the file.
            try edit(document, to: document.currentText + "draft\n")
            urls.append(url)
        }

        let entries = try restore(urls)

        XCTAssertEqual(entries.compactMap { $0["encoding"] as? String }, files.map(\.0))
        for (url, (storedValue, _)) in zip(urls, files) {
            let document = try restored(url)
            XCTAssertTrue(document.isDirty, storedValue)
            XCTAssertEqual(document.encoding.rawValue, storedValue)
        }
    }

    /// The session types of the 2.0.0 (2) build (`5dbed4a`), with the encodings it knew.
    private struct OlderSessionDoc: Decodable {
        enum Encoding: String, Decodable { case utf8, utf8bom, utf16le, utf16be, latin1 }
        var id: UUID?
        var path: String?
        var draft: String?
        var cursor: Int
        var encoding: Encoding
        var eol: LineEnding
        var language: Language?
        var dirty: Bool
        var bookmarks: [Int]?
    }

    private struct OlderSessionState: Decodable {
        var docs: [OlderSessionDoc]
        var activeIndex: Int
        var sidebarVisible: Bool?
        var rightPanelVisible: Bool?
        var bottomPanelVisible: Bool?
    }

    func testSessionFileStaysReadableByOlderBuilds() throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let url = try file("older-\(name).txt", utf16(Self.sample, bigEndian: bigEndian, mark: false))
            let document = try open(url)
            try edit(document, to: Self.sample + "draft\n")

            let entries = try restore([url])

            let entry = try XCTUnwrap(entries.first)
            XCTAssertEqual(entry["encoding"] as? String, bigEndian ? "utf16be" : "utf16le", name)
            XCTAssertEqual(entry["noBOM"] as? Bool, true, name)
            let older = try JSONDecoder().decode(OlderSessionState.self, from: Data(contentsOf: sessionURL))
            XCTAssertFalse(older.docs.isEmpty, name)
            let draft = try restored(url)
            XCTAssertTrue(draft.isDirty, name)
            XCTAssertEqual(draft.currentText, Self.sample + "draft\n", name)
            XCTAssertEqual(draft.encoding.rawValue, unmarkedStoredValue(bigEndian: bigEndian), name)
        }
    }
}
