import XCTest
@testable import NoteClarity

final class ProbeTests: XCTestCase {
    private func makeInstance(id: String, js: String, perms: [String]) throws -> PluginInstance {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try js.write(to: dir.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
        let permList = perms.map { "\"\($0)\"" }.joined(separator: ",")
        let json = "{\"id\":\"\(id)\",\"name\":\"probe\",\"version\":\"1\",\"apiVersion\":\"1.0\",\"main\":\"main.js\",\"permissions\":[\(permList)]}"
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
        let inst = PluginInstance(manifest: manifest, directory: dir, mainURL: dir.appendingPathComponent("main.js"),
                                  granted: Set(perms), manager: AppState.shared.plugins)
        try inst.load()
        return inst
    }

    /// Two plugin IDs that differ only by letter case: both valid, distinct grant keys, one storage file?
    func testProbe_caseVariantIDsShareStorage() throws {
        XCTAssertTrue(PluginPathPolicy.isValidID("probe.case"))
        XCTAssertTrue(PluginPathPolicy.isValidID("Probe.Case"))
        let a = try makeInstance(id: "probe.case", js: "noteclarity.storage.set('secret', 'written-by-lowercase');", perms: ["storage"])
        let b = try makeInstance(id: "Probe.Case", js: "var seen = noteclarity.storage.get('secret');", perms: ["storage"])
        let seen = b.context?.evaluateScript("seen")?.toString() ?? "nil"
        print("PROBE caseVariant: plugin 'Probe.Case' read ->", seen)
        _ = a
        XCTAssertEqual(seen, "written-by-lowercase", "PROBE RESULT: case-variant IDs do NOT share storage")
    }

    /// Replace (one at a time) with Find-in-selection on: does it stay inside the original selection?
    func testProbe_replaceCurrentLeavesSelectionScope() throws {
        let app = AppState.shared
        let c = try XCTUnwrap(app.activeController)
        c.setTextProgrammatic("aaaa aaaa")
        c.textView.setSelectedRange(NSRange(location: 0, length: 4))
        app.setFindInSelection(true)
        app.findState.query = "a"
        app.findState.replacement = ""
        c.textView.setSelectedRange(NSRange(location: 0, length: 0))
        app.findNext()
        for _ in 0..<8 { app.replaceCurrent() }
        print("PROBE scope: text after 8x Replace within selection of first word -> '\(c.text)'")
        app.setFindInSelection(false)
        XCTAssertEqual(c.text, " aaaa", "PROBE RESULT: replace escaped the original selection")
    }

    /// Runs alone (it is expected to take the host process down).
    func testProbe_setCursorWithoutArgument() throws {
        XCTAssertNotNil(AppState.shared.activeController)
        _ = try makeInstance(id: "probe.nan", js: "noteclarity.editor.setCursor();", perms: ["editor.write"])
        print("PROBE setCursor: survived")
    }
}
