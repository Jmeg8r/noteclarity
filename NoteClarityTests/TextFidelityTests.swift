import JavaScriptCore
import XCTest
@testable import NoteClarity

/// Text a plugin writes, and a UTF-16 file's byte-order mark, must not change the bytes a
/// save writes (P2-06, P2-07).
///
/// `check-red.sh` runs this file against the source before the fix, so it uses only API
/// that source has: a BOM-less encoding is taken from what `FileEncoding.decode` returns
/// for BOM-less bytes, never named. Two rules keep that run honest:
/// - every assertion about behaviour goes through `expect`, which tags its message;
/// - everything a test merely needs (a fixture opening, a save succeeding where the test
///   is not about the save failing) goes through `need` or throws, so it can never be
///   counted as the behaviour failing.
final class TextFidelityTests: XCTestCase {
    private let app = AppState.shared
    private var folder: URL!
    private var originalConfirm: ((Document) -> Bool)!
    private var originalAskReload: ((Document, Bool) -> Bool)!
    private var instance: PluginInstance?

    private static let sample = "first line\nsecond line\n"
    private static let cjk = "\u{4F60}\u{597D}"
    private static let storedValues = ["utf8", "utf8bom", "utf16le", "utf16be", "latin1"]

    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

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
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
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

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func bytes(_ url: URL) throws -> [UInt8] { Array(try Data(contentsOf: url)) }

    private func utf16(_ text: String, bigEndian: Bool, mark: Bool) -> [UInt8] {
        let body = text.data(using: bigEndian ? .utf16BigEndian : .utf16LittleEndian) ?? Data()
        return (mark ? (bigEndian ? [0xFE, 0xFF] : [0xFF, 0xFE]) : []) + Array(body)
    }

    /// The encoding the app gives a UTF-16 file with no mark.
    private func unmarkedEncoding(bigEndian: Bool) -> FileEncoding {
        FileEncoding.decode(Data(utf16(Self.sample, bigEndian: bigEndian, mark: false))).encoding
    }

    private func unmarkedStoredValue(bigEndian: Bool) -> String { bigEndian ? "utf16beNoBOM" : "utf16leNoBOM" }
    private func markedStoredValue(bigEndian: Bool) -> String { bigEndian ? "utf16be" : "utf16le" }

    private func open(_ url: URL) throws -> Document {
        app.open(urls: [url])
        let deadline = Date().addingTimeInterval(10)
        while !same(app.activeDocument?.url, url), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let document = app.activeDocument, same(document.url, url) else {
            throw Prerequisite(description: "could not open \(url.lastPathComponent)")
        }
        return document
    }

    private func edit(_ document: Document, to text: String) throws {
        try XCTUnwrap(document.controller).replaceAllUndoable(text)
        try need(document.currentText == text, "the editor did not take the test's text")
    }

    private func save(_ document: Document) throws {
        try need(app.save(document), "save returned false for \(document.displayName)")
    }

    /// Throws the buffer and the encoding away in memory, then reloads through the app, so
    /// what the caller sees afterwards can only have come from the file.
    private func reload(_ document: Document) throws {
        try need(app.activeDocument === document, "the document under test is not the active one")
        try edit(document, to: "scratch that is not in the file")
        document.encoding = .latin1
        app.askReload = { _, _ in true }
        app.reloadActiveFromDisk()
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

    /// Runs plugin script and throws if it did not finish: a JavaScript exception is logged
    /// by the host, not raised, and would otherwise look like the editor ignoring the call.
    private func run(_ source: String, in context: JSContext) throws {
        context.exception = nil
        let finished = context.evaluateScript("(function () { \(source); return true; })()")
        try need(context.exception == nil && finished?.toBool() == true, "plugin script did not complete: \(source)")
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
        try need(entries.count == urls.count, "the session does not hold every tab under test")
        session["docs"] = entries
        session["activeIndex"] = 0
        try JSONSerialization.data(withJSONObject: session).write(to: sessionURL)
        for document in app.documents where urls.contains(where: { same(document.url, $0) }) {
            document.isDirty = false
            app.requestClose(document)
        }
        try need(!app.documents.contains { doc in urls.contains { same(doc.url, $0) } }, "a tab under test did not close")
        app.restoreSession()
        return entries
    }

    private func restored(_ url: URL) throws -> Document {
        guard let document = app.documents.last(where: { same($0.url, url) }) else {
            throw Prerequisite(description: "\(url.lastPathComponent) was not restored")
        }
        return document
    }

    private func units(_ text: String) -> [UInt16] { Array(text.utf16) }

    // MARK: - P2-06: plugin text

    func testPluginWritesLeaveNoCarriageReturnInTheBuffer() throws {
        let document = try open(try file("plugin.txt", Data("0123456789".utf8)))
        let controller = try XCTUnwrap(document.controller)
        let context = try writingPlugin()

        try run("noteclarity.editor.setText('a\\r\\nb\\rc\\n')", in: context)
        expect(units(controller.text), units("a\nb\nc\n"), "setText holds CRLF and CR as LF")

        controller.textView.setSelectedRange(NSRange(location: 0, length: 1))
        try run("noteclarity.editor.replaceSelection('x\\r\\ny\\rz')", in: context)
        expect(units(controller.text), units("x\ny\nz\nb\nc\n"), "replaceSelection holds CRLF and CR as LF")

        try run("noteclarity.editor.setText('one')", in: context)
        try run("noteclarity.editor.insertAt(0, 'p\\r\\nq\\r')", in: context)
        expect(units(controller.text), units("p\nq\none"), "insertAt holds CRLF and CR as LF")

        // A combining mark after the line ending must not hide it from the conversion.
        try run("noteclarity.editor.setText('x\\r\\n\\u0301y')", in: context)
        expect(units(controller.text), [120, 10, 769, 121], "CRLF before a combining mark becomes one LF")
        try run("noteclarity.editor.setText('w\\r\\u0301z')", in: context)
        expect(units(controller.text), [119, 10, 769, 122], "CR before a combining mark becomes one LF")
    }

    func testReplaceSelectionPutsTheCaretAfterTheNormalizedText() throws {
        let document = try open(try file("caret.txt", Data("0123456789".utf8)))
        let controller = try XCTUnwrap(document.controller)
        let context = try writingPlugin()
        controller.textView.setSelectedRange(NSRange(location: 2, length: 3))

        // Six UTF-16 units arrive (a surrogate pair, CR, LF, y, z); five are inserted.
        try run("noteclarity.editor.replaceSelection('\\uD83D\\uDE00\\r\\nyz')", in: context)

        expect(units(controller.text), units("01\u{1F600}\nyz56789"), "the text is inserted as LF")
        expect(controller.caretOffset, 7, "the caret is after the text as inserted")
    }

    func testSaveAfterPluginInsertWritesOnlyTheDocumentsLineEnding() throws {
        let url = try file("crlf.txt", Data("a\r\nb\r\n".utf8))
        let document = try open(url)
        try need(document.lineEnding == .crlf, "the fixture did not open as a CRLF document")
        let context = try writingPlugin()

        try run("noteclarity.editor.insertAt(0, 'x\\r\\ny\\r\\n')", in: context)
        // The insertion happened, in whichever line-ending form: the save is what is judged.
        try need(LineEnding.normalizeToLF(document.currentText) == "x\ny\na\nb\n", "the plugin's text is not in the buffer")
        try save(document)
        expect(try bytes(url), Array("x\r\ny\r\na\r\nb\r\n".utf8), "the save writes CRLF only")

        // The same with a combining mark straight after a line ending.
        try run("noteclarity.editor.setText('x\\r\\n\\u0301y\\n')", in: context)
        try save(document)
        expect(try bytes(url), [120, 13, 10, 0xCC, 0x81, 121, 13, 10], "CRLF before a combining mark is written once")
    }

    // MARK: - P2-07: byte-order mark

    func testBOMlessUTF16DecodesAndEncodesToTheSameBytes() {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let data = Data(utf16(Self.sample, bigEndian: bigEndian, mark: false))
            let decoded = FileEncoding.decode(data)
            expect(decoded.text, Self.sample, "decoded text \(name)")
            expect(decoded.encoding.encodeExact(decoded.text), data, "encoding it again gives the same bytes \(name)")
        }
    }

    private func checkSavesKeepTheForm(mark: Bool, prefix: String) throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let original = utf16(Self.sample, bigEndian: bigEndian, mark: mark)
            let url = try file("\(prefix)-\(name).txt", Data(original))
            let document = try open(url)
            try save(document)
            expect(try bytes(url), original, "an unedited save leaves the bytes \(name)")
            // An edited save shows the write ran and still keeps the form.
            let longer = Self.sample + "third line\n"
            try edit(document, to: longer)
            try save(document)
            expect(try bytes(url), utf16(longer, bigEndian: bigEndian, mark: mark), "an edited save keeps the form \(name)")
        }
    }

    func testBOMlessUTF16FilesSaveWithoutGainingAMark() throws {
        try checkSavesKeepTheForm(mark: false, prefix: "plain")
    }

    func testUTF16FilesWithAMarkKeepItOnSave() throws {
        try checkSavesKeepTheForm(mark: true, prefix: "marked")
    }

    func testBOMlessUTF16EncodingSurvivesReloadSessionAndSaveAs() throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let stored = unmarkedStoredValue(bigEndian: bigEndian)
            let url = try file("survives-\(name).txt", Data(utf16(Self.sample, bigEndian: bigEndian, mark: false)))
            var document = try open(url)
            expect(document.encoding.rawValue, stored, "opened as the BOM-less encoding \(name)")

            // Reload after an outside edit that keeps the file BOM-less.
            let longer = Self.sample + "third line\n"
            let edited = utf16(longer, bigEndian: bigEndian, mark: false)
            try Data(edited).write(to: url)
            app.askReload = { _, _ in true }
            app.recheckAllDocumentsForExternalChanges()
            try need(document.currentText == longer, "the outside edit was not reloaded")
            expect(document.encoding.rawValue, stored, "the encoding survives a reload \(name)")

            // Session save and restore of the clean tab.
            let entries = try restore([url])
            expect(entries.first?["noBOM"] as? Bool, true, "the session entry records no mark \(name)")
            document = try restored(url)
            try need(document.currentText == longer, "the restored tab does not hold the file's text")
            expect(document.encoding.rawValue, stored, "the encoding survives a session restore \(name)")

            // Save As to a new name writes no mark.
            let copy = folder.appendingPathComponent("survives-\(name)-copy.txt")
            try need(app.saveAs(document, to: copy), "Save As returned false")
            expect(try bytes(copy), edited, "Save As writes no mark \(name)")
        }
    }

    func testTheChosenFormAndWhatCanBeReadBackDecideTheMark() throws {
        let marked = utf16(Self.sample, bigEndian: false, mark: true)
        let unmarked = utf16(Self.sample, bigEndian: false, mark: false)
        let url = try file("choose.txt", Data(marked))
        let document = try open(url)
        try need(document.encoding == .utf16le, "the marked fixture did not open as utf16le")

        app.setEncoding(unmarkedEncoding(bigEndian: false))
        try save(document)
        expect(try bytes(url), unmarked, "choosing the BOM-less form writes no mark")

        app.setEncoding(.utf16le)
        try save(document)
        expect(try bytes(url), marked, "choosing the marked form writes the mark")

        // R9: the BOM-less form chosen for text that would not be read back as it. The save
        // keeps the mark, and only then do the document and a new message say so.
        try edit(document, to: Self.cjk)
        app.setEncoding(unmarkedEncoding(bigEndian: false))
        expect(document.encoding.rawValue, "utf16leNoBOM", "the BOM-less form can be chosen")
        var before = Set(app.toasts.map(\.id))
        try save(document)
        expect(try bytes(url), utf16(Self.cjk, bigEndian: false, mark: true), "unrecognisable text keeps the mark")
        expect(document.encoding.rawValue, "utf16le", "the document becomes the marked encoding")
        expect(app.toasts.filter { !before.contains($0.id) }.map { $0.text.contains("byte-order mark") && $0.text.contains("UTF-16 LE (no BOM)") },
               [true], "one new message names the mark and the form that was chosen")

        // A write that fails changes neither the encoding nor what the user is told.
        try edit(document, to: Self.cjk + Self.cjk)
        app.setEncoding(unmarkedEncoding(bigEndian: false))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        before = Set(app.toasts.map(\.id))
        let saved = app.save(document)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try need(!saved, "the save into a read-only folder did not fail")
        expect(document.encoding.rawValue, "utf16leNoBOM", "a failed write leaves the chosen encoding")
        expect(app.toasts.filter { !before.contains($0.id) }.contains { $0.text.contains("byte-order mark") }, false,
               "a failed write announces no mark")
        expect(try bytes(url), utf16(Self.cjk, bigEndian: false, mark: true), "a failed write leaves the file")
        document.isDirty = false
        app.requestClose(document)

        // R9 again: a document emptied while still BOM-less reads back as UTF-8, so it is
        // written as the mark alone and what is typed next is still UTF-16.
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let marked = markedStoredValue(bigEndian: bigEndian)
            let emptied = try file("emptied-\(name).txt", Data(utf16(Self.sample, bigEndian: bigEndian, mark: false)))
            var tab = try open(emptied)
            expect(tab.encoding.rawValue, unmarkedStoredValue(bigEndian: bigEndian), "still BOM-less before it is emptied \(name)")

            try edit(tab, to: "")
            try save(tab)
            expect(try bytes(emptied), utf16("", bigEndian: bigEndian, mark: true), "the emptied file is the mark alone \(name)")
            expect(tab.encoding.rawValue, marked, "the tab becomes the marked encoding \(name)")

            try reload(tab)
            expect(tab.currentText, "", "a reload reads the emptied file \(name)")
            expect(tab.encoding.rawValue, marked, "a reload reads the marked encoding \(name)")

            try edit(tab, to: "ab")
            try save(tab)
            expect(try bytes(emptied), utf16("ab", bigEndian: bigEndian, mark: true), "text typed afterwards is saved as UTF-16 \(name)")

            // A clean session restore of the emptied file reads the mark too.
            try edit(tab, to: "")
            try save(tab)
            _ = try restore([emptied])
            tab = try restored(emptied)
            expect(tab.encoding.rawValue, marked, "a session restore reads the marked encoding \(name)")
        }
    }

    func testABOMlessFileThatCouldNotBeRecognisedIsSavedWithAMark() throws {
        for bigEndian in [false, true] {
            let name = bigEndian ? "BE" : "LE"
            let marked = markedStoredValue(bigEndian: bigEndian)
            // Four Latin letters give the detector its zero bytes; the two CJK characters have none.
            let url = try file("cjk-\(name).txt", Data(utf16("abcd" + Self.cjk, bigEndian: bigEndian, mark: false)))
            let document = try open(url)
            try need(document.currentText == "abcd" + Self.cjk, "the fixture did not open as UTF-16")

            try edit(document, to: Self.cjk)
            try save(document)
            expect(try bytes(url), utf16(Self.cjk, bigEndian: bigEndian, mark: true), "the file is written with a mark \(name)")
            expect(document.encoding.rawValue, marked, "the document has the marked encoding \(name)")

            // The app reads its own file back as what it wrote.
            try reload(document)
            expect(document.currentText, Self.cjk, "a reload reads the same text \(name)")
            expect(document.encoding.rawValue, marked, "a reload reads the marked encoding \(name)")
        }
    }

    // MARK: - Names, stored values and the session file

    func testUTF16EntriesHaveTheNamesInTheSpec() {
        expect(FileEncoding.utf16le.displayName, "UTF-16 LE BOM", "marked LE name")
        expect(FileEncoding.utf16be.displayName, "UTF-16 BE BOM", "marked BE name")
        expect(unmarkedEncoding(bigEndian: false).displayName, "UTF-16 LE (no BOM)", "BOM-less LE name")
        expect(unmarkedEncoding(bigEndian: true).displayName, "UTF-16 BE (no BOM)", "BOM-less BE name")
    }

    func testStoredEncodingValuesKeepTheirMeaning() throws {
        let expected: [(String, [UInt8])] = [
            ("utf8", [0x61]),
            ("utf8bom", [0xEF, 0xBB, 0xBF, 0x61]),
            ("utf16le", [0xFF, 0xFE, 0x61, 0x00]),
            ("utf16be", [0xFE, 0xFF, 0x00, 0x61]),
            ("latin1", [0x61]),
        ]
        try need(expected.map(\.0) == Self.storedValues, "the table does not list the five stored values")
        for (storedValue, bytes) in expected {
            expect(FileEncoding(rawValue: storedValue)?.encodeExact("a"), Data(bytes), "\(storedValue) writes what it wrote")
        }
        // Latin-1 and UTF-8 differ once the text leaves ASCII.
        expect(FileEncoding(rawValue: "latin1")?.encodeExact("\u{E9}"), Data([0xE9]), "latin1 is one byte per character")
        expect(FileEncoding(rawValue: "utf8")?.encodeExact("\u{E9}"), Data([0xC3, 0xA9]), "utf8 is UTF-8")
    }

    func testASessionRestoresEveryStoredEncoding() throws {
        let files: [(String, [UInt8])] = [
            ("utf8", Array(Self.sample.utf8)),
            ("utf8bom", [0xEF, 0xBB, 0xBF] + Array(Self.sample.utf8)),
            ("utf16le", utf16(Self.sample, bigEndian: false, mark: true)),
            ("utf16be", utf16(Self.sample, bigEndian: true, mark: true)),
            ("latin1", [0x63, 0x61, 0x66, 0xE9, 0x0A]),
        ]
        var urls: [URL] = []
        for (storedValue, data) in files {
            let url = try file("s-\(storedValue).txt", Data(data))
            let document = try open(url)
            try need(document.encoding.rawValue == storedValue, "the \(storedValue) fixture opened as \(document.encoding.rawValue)")
            // An unsaved draft: its encoding comes back from the session entry, not the file.
            try edit(document, to: document.currentText + "draft\n")
            urls.append(url)
        }

        let entries = try restore(urls)

        expect(entries.compactMap { $0["encoding"] as? String }, files.map(\.0), "the entries hold the five stored values")
        for (url, (storedValue, _)) in zip(urls, files) {
            let document = try restored(url)
            try need(document.isDirty, "the \(storedValue) tab did not come back as a draft")
            expect(document.encoding.rawValue, storedValue, "the \(storedValue) draft keeps its encoding")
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
            let url = try file("older-\(name).txt", Data(utf16(Self.sample, bigEndian: bigEndian, mark: false)))
            let document = try open(url)
            try edit(document, to: Self.sample + "draft\n")

            let entries = try restore([url])

            expect(entries.first?["encoding"] as? String, markedStoredValue(bigEndian: bigEndian), "the entry holds a value older builds know \(name)")
            expect(entries.first?["noBOM"] as? Bool, true, "the entry records no mark \(name)")
            let older = try? JSONDecoder().decode(OlderSessionState.self, from: Data(contentsOf: sessionURL))
            expect(older?.docs.count, 1, "the older build's session types decode the file \(name)")
            let draft = try restored(url)
            try need(draft.isDirty && draft.currentText == Self.sample + "draft\n", "the draft did not come back")
            expect(draft.encoding.rawValue, unmarkedStoredValue(bigEndian: bigEndian), "the draft comes back BOM-less \(name)")
        }
    }
}
