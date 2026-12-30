import JavaScriptCore
import XCTest
@testable import NoteClarity

/// Text a plugin writes, and a UTF-16 file's byte-order mark, must not change the bytes a
/// save writes (P2-06, P2-07). The BOM-less encodings are reached through their stored
/// values so this file also builds against the code before the fix.
final class TextFidelityTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalConfirm: ((Document) -> Bool)!
    private var originalAskReload: ((Document, Bool) -> Bool)!
    private var instance: PluginInstance?

    private static let bomLE: [UInt8] = [0xFF, 0xFE]
    private static let bomBE: [UInt8] = [0xFE, 0xFF]
    private static let sample = "first line\nsecond line\n"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("nc-textfidelity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        originalConfirm = app.confirmMixedEndingsSave
        originalAskReload = app.askReload
    }

    override func tearDownWithError() throws {
        instance?.unload()
        instance = nil
        app.confirmMixedEndingsSave = originalConfirm
        app.askReload = originalAskReload
        for document in app.documents where document.url?.path.contains("nc-textfidelity-") == true {
            document.isDirty = false
            app.requestClose(document)
        }
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: - Helpers

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func utf16(_ text: String, bigEndian: Bool, mark: Bool) throws -> Data {
        let body = try XCTUnwrap(text.data(using: bigEndian ? .utf16BigEndian : .utf16LittleEndian))
        return mark ? Data(bigEndian ? Self.bomBE : Self.bomLE) + body : body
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

    private func encoding(_ storedValue: String) throws -> FileEncoding {
        try XCTUnwrap(FileEncoding(rawValue: storedValue), "no encoding is stored as \(storedValue)")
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

    private func sessionEntries(endingIn suffixes: [String]) throws -> (URL, [String: Any], [[String: Any]]) {
        let sessionURL = AppState.supportDirectory.appendingPathComponent("session.json")
        let session = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: sessionURL)) as? [String: Any])
        let entries = try XCTUnwrap(session["docs"] as? [[String: Any]]).filter { entry in
            suffixes.contains { (entry["path"] as? String)?.hasSuffix($0) == true }
        }
        return (sessionURL, session, entries)
    }

    /// Saves the session, keeps only the named tabs in it, closes them and restores.
    private func restore(_ names: [String]) throws -> [[String: Any]] {
        app.saveSession()
        var (sessionURL, session, entries) = try sessionEntries(endingIn: names)
        XCTAssertEqual(entries.count, names.count)
        session["docs"] = entries
        session["activeIndex"] = 0
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        for document in app.documents where names.contains(document.url?.lastPathComponent ?? "") {
            document.isDirty = false
            app.requestClose(document)
        }
        app.restoreSession()
        entries = entries.sorted { ($0["path"] as? String ?? "") < ($1["path"] as? String ?? "") }
        return entries
    }

    private func restored(_ name: String) throws -> Document {
        try XCTUnwrap(app.documents.last { $0.url?.lastPathComponent == name })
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

        context.evaluateScript("noteclarity.editor.insertAt(0, 'p\\r\\nq\\r')")
        XCTAssertEqual(controller.text, "p\nq\nx\ny\nz\nb\nc\n")
        XCTAssertFalse(controller.text.contains("\r"))
    }

    func testReplaceSelectionPutsTheCaretAfterTheNormalizedText() throws {
        let document = try open(try file("caret.txt", Data("0123456789".utf8)))
        let controller = try XCTUnwrap(document.controller)
        let context = try writingPlugin()
        controller.textView.setSelectedRange(NSRange(location: 2, length: 3))

        context.evaluateScript("noteclarity.editor.replaceSelection('x\\r\\ny')")

        XCTAssertEqual(controller.text, "01x\ny56789")
        XCTAssertEqual(controller.caretOffset, 5)
    }

    func testSaveAfterPluginInsertWritesOnlyTheDocumentsLineEnding() throws {
        let url = try file("crlf.txt", Data("a\r\nb\r\n".utf8))
        let document = try open(url)
        XCTAssertEqual(document.lineEnding, .crlf)
        let context = try writingPlugin()

        context.evaluateScript("noteclarity.editor.insertAt(0, 'x\\r\\ny\\r\\n')")

        XCTAssertTrue(app.save(document))
        XCTAssertEqual(String(decoding: try Data(contentsOf: url), as: UTF8.self), "x\r\ny\r\na\r\nb\r\n")
    }

    // MARK: - P2-07: byte-order mark

    func testBOMlessUTF16DecodesAndEncodesToTheSameBytes() throws {
        for bigEndian in [false, true] {
            let data = try utf16(Self.sample, bigEndian: bigEndian, mark: false)
            let decoded = FileEncoding.decode(data)
            XCTAssertEqual(decoded.text, Self.sample)
            XCTAssertEqual(decoded.encoding.encodeExact(decoded.text), data, bigEndian ? "BE" : "LE")
        }
    }

    func testBOMlessUTF16FilesSaveUneditedWithIdenticalBytes() throws {
        for bigEndian in [false, true] {
            let data = try utf16(Self.sample, bigEndian: bigEndian, mark: false)
            let url = try file(bigEndian ? "plain-be.txt" : "plain-le.txt", data)
            let document = try open(url)
            XCTAssertTrue(app.save(document))
            XCTAssertEqual(try Data(contentsOf: url), data, bigEndian ? "BE" : "LE")
        }
    }

    func testUTF16FilesWithAMarkSaveUneditedWithIdenticalBytes() throws {
        for bigEndian in [false, true] {
            let data = try utf16(Self.sample, bigEndian: bigEndian, mark: true)
            let url = try file(bigEndian ? "marked-be.txt" : "marked-le.txt", data)
            let document = try open(url)
            XCTAssertTrue(app.save(document))
            XCTAssertEqual(try Data(contentsOf: url), data, bigEndian ? "BE" : "LE")
        }
    }

    func testBOMlessUTF16EncodingSurvivesSessionReloadAndSaveAs() throws {
        let plain = try encoding("utf16leNoBOM")
        let data = try utf16(Self.sample, bigEndian: false, mark: false)
        let url = try file("survives.txt", data)
        var document = try open(url)
        XCTAssertEqual(document.encoding, plain)

        // Reload after an outside edit that keeps the file BOM-less.
        let edited = try utf16(Self.sample + "third line\n", bigEndian: false, mark: false)
        try edited.write(to: url)
        app.askReload = { _, _ in true }
        app.recheckAllDocumentsForExternalChanges()
        XCTAssertEqual(document.encoding, plain)

        // Session save and restore.
        let entries = try restore(["survives.txt"])
        XCTAssertEqual(entries.first?["encoding"] as? String, "utf16leNoBOM")
        document = try restored("survives.txt")
        XCTAssertEqual(document.encoding, plain)

        // Save As to a new name.
        let copy = folder.appendingPathComponent("survives-copy.txt")
        XCTAssertTrue(app.saveAs(document, to: copy))
        XCTAssertEqual(document.encoding, plain)
        XCTAssertEqual(try Data(contentsOf: copy), edited)
    }

    func testChoosingAUTF16FormDecidesWhetherTheSaveWritesAMark() throws {
        let plain = try encoding("utf16leNoBOM")
        let marked = try utf16(Self.sample, bigEndian: false, mark: true)
        let unmarked = try utf16(Self.sample, bigEndian: false, mark: false)
        let url = try file("choose.txt", marked)
        let document = try open(url)
        XCTAssertEqual(document.encoding, .utf16le)

        app.setEncoding(plain)
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try Data(contentsOf: url), unmarked)

        app.setEncoding(.utf16le)
        XCTAssertTrue(app.save(document))
        XCTAssertEqual(try Data(contentsOf: url), marked)
    }

    // MARK: - Names and stored values

    func testUTF16EntriesHaveTheNamesInTheSpec() throws {
        XCTAssertEqual(FileEncoding.utf16le.displayName, "UTF-16 LE BOM")
        XCTAssertEqual(FileEncoding.utf16be.displayName, "UTF-16 BE BOM")
        XCTAssertEqual(try encoding("utf16leNoBOM").displayName, "UTF-16 LE (no BOM)")
        XCTAssertEqual(try encoding("utf16beNoBOM").displayName, "UTF-16 BE (no BOM)")
    }

    func testNewFileEncodingsAreTheFiveExistingOnes() {
        XCTAssertEqual(FileEncoding.forNewFiles.map(\.rawValue), ["utf8", "utf8bom", "utf16le", "utf16be", "latin1"])
        XCTAssertEqual(Set(FileEncoding.allCases).subtracting(FileEncoding.forNewFiles), [.utf16leNoBOM, .utf16beNoBOM])
    }

    func testStoredEncodingValuesKeepTheirMeaning() throws {
        let expected: [(String, [UInt8])] = [
            ("utf8", [0x61]),
            ("utf8bom", [0xEF, 0xBB, 0xBF, 0x61]),
            ("utf16le", [0xFF, 0xFE, 0x61, 0x00]),
            ("utf16be", [0xFE, 0xFF, 0x00, 0x61]),
            ("latin1", [0x61]),
        ]
        for (storedValue, bytes) in expected {
            XCTAssertEqual(try encoding(storedValue).encodeExact("a"), Data(bytes), storedValue)
        }
    }

    func testASessionInTheCurrentFormatRestoresEveryEncoding() throws {
        let files: [(String, String, Data)] = [
            ("s-latin1.txt", "latin1", Data([0x63, 0x61, 0x66, 0xE9, 0x0A])),
            ("s-utf16be.txt", "utf16be", try utf16(Self.sample, bigEndian: true, mark: true)),
            ("s-utf16le.txt", "utf16le", try utf16(Self.sample, bigEndian: false, mark: true)),
            ("s-utf8.txt", "utf8", Data(Self.sample.utf8)),
            ("s-utf8bom.txt", "utf8bom", Data([0xEF, 0xBB, 0xBF]) + Data(Self.sample.utf8)),
        ]
        for (name, storedValue, data) in files {
            let document = try open(try file(name, data))
            XCTAssertEqual(document.encoding.rawValue, storedValue, name)
        }

        let entries = try restore(files.map(\.0))

        XCTAssertEqual(entries.compactMap { $0["encoding"] as? String }, files.map(\.1))
        for (name, storedValue, _) in files {
            XCTAssertEqual(try restored(name).encoding.rawValue, storedValue, name)
        }
    }
}
