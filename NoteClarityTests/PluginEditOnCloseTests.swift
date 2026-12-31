import XCTest
@testable import NoteClarity

/// What happens to an edit a plugin makes in its `document.saved` event when the save came
/// from a close or quit question.
final class PluginEditOnCloseTests: XCTestCase {
    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    private let app = AppState.shared
    private let pluginID = "nc.fixture.saved"
    private let enabledKey = "nc.plugin.enabled"
    private var pluginFolder: URL { PluginManager.pluginsDirectory.appendingPathComponent(pluginID, isDirectory: true) }
    /// Set last in setup. nil means setup failed, and teardown has nothing of its own to undo.
    private var folder: URL?
    private var originalAskSave: ((Document) -> AppState.SaveChoice)!
    private var originalEnabled: [String: Any]?
    private var shown: Set<UUID> = []

    /// Adds one line the first time a text is saved, as a formatter would, and none after that.
    private let formatter = """
        module.exports.activate = function () {
            noteclarity.events.on("document.saved", function () {
                var text = noteclarity.editor.getText();
                if (text.indexOf("by plugin") < 0) { noteclarity.editor.setText(text + "\\nby plugin"); }
            });
        };
        """
    /// Hears the same event and only reads.
    private let reader = """
        module.exports.activate = function () {
            noteclarity.events.on("document.saved", function () { noteclarity.editor.getText(); });
        };
        """

    override func setUpWithError() throws {
        try need(AppProfile.isIsolated, "NOTECLARITY_SUPPORT_DIR is not set, so this would touch the real profile")
        let created = FileManager.default.temporaryDirectory.appendingPathComponent("nc-plugin-close-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: created, withIntermediateDirectories: true)
        originalAskSave = app.askSaveBeforeClosing
        originalEnabled = AppProfile.defaults.dictionary(forKey: enabledKey)
        shown = Set(app.toasts.map(\.id))
        folder = try FileSaver.target(of: created)
    }

    override func tearDownWithError() throws {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: pluginFolder)
        app.plugins.grantStore.removeGrant(for: pluginID)
        AppProfile.defaults.set(originalEnabled, forKey: enabledKey)
        app.plugins.reload()
        app.askSaveBeforeClosing = originalAskSave
        for document in ownTabs {
            document.isDirty = false
            app.requestClose(document)
        }
        app.toasts.removeAll { !shown.contains($0.id) }
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: Helpers

    private func need(_ condition: Bool, _ what: String) throws {
        if !condition { throw Prerequisite(description: what) }
    }

    private func expect<T: Equatable>(_ actual: @autoclosure () throws -> T, _ expected: T, _ what: String, line: UInt = #line) {
        XCTAssertEqual(try actual(), expected, "BEHAVIOUR: \(what)", line: line)
    }

    private var ownTabs: [Document] {
        guard let folder else { return [] }
        let prefix = folder.standardizedFileURL.path + "/"
        return app.documents.filter { $0.url?.path.hasPrefix(prefix) == true }
    }

    /// Installs a plugin with the approval already given, so that no question is asked.
    private func load(_ source: String) throws {
        try FileManager.default.createDirectory(at: pluginFolder, withIntermediateDirectories: true)
        let main = pluginFolder.appendingPathComponent("main.js")
        try Data(source.utf8).write(to: main)
        let permissions = ["editor.read", "editor.write"]
        let manifest: [String: Any] = ["id": pluginID, "name": "Fixture", "version": "1.0.0", "apiVersion": "1.0",
                                       "main": "main.js", "permissions": permissions]
        try JSONSerialization.data(withJSONObject: manifest).write(to: pluginFolder.appendingPathComponent("plugin.json"))
        let identity = try XCTUnwrap(PluginIdentity.digest(directory: pluginFolder, mainURL: main))
        app.plugins.grantStore.setGrant(PluginGrant(permissions: Set(permissions), identity: identity), for: pluginID)
        var enabled = originalEnabled ?? [:]
        enabled[pluginID] = true
        AppProfile.defaults.set(enabled, forKey: enabledKey)
        app.plugins.reload()
        try need(app.plugins.instances[pluginID] != nil, "the plugin did not load")
    }

    /// Opens a file and changes its text, so that closing it asks.
    private func openEdited(_ name: String) throws -> (document: Document, file: URL) {
        let url = folder!.appendingPathComponent(name)
        try Data("saved".utf8).write(to: url)
        app.open(urls: [url])
        let path = url.standardizedFileURL.path
        let deadline = Date().addingTimeInterval(10)
        while app.activeDocument?.url?.path != path, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let document = try XCTUnwrap(app.activeDocument)
        try need(document.url?.path == path, "\(name) did not open")
        app.controller(for: document).replaceAllUndoable("edited")
        try need(document.isDirty && document.currentText == "edited", "the edit did not make the tab dirty")
        return (document, url)
    }

    private func contents(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    private func expectKept(_ document: Document, _ file: URL, line: UInt = #line) {
        expect(contents(file), "edited", "the user's text is saved", line: line)
        expect(app.documents.contains { $0.id == document.id }, true, "the tab stays open", line: line)
        expect(document.currentText, "edited\nby plugin", "the plugin's edit is in it", line: line)
        expect(document.isDirty, true, "it counts as unsaved", line: line)
        expect(app.toasts.contains { !shown.contains($0.id) && $0.text.contains(file.lastPathComponent) && $0.text.contains("changed again") },
               true, "a message says why", line: line)
    }

    // MARK: P2-30

    func testClosingKeepsATabThatAPluginEditedOnSave() throws {
        try load(formatter)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        expectKept(document, file)
        // The plugin has nothing left to add, so the same answer now closes the tab.
        app.requestClose(document)
        expect(contents(file), "edited\nby plugin", "a second close saves the plugin's edit")
        expect(ownTabs.count, 0, "and closes the tab")
    }

    func testClosingOthersKeepsATabThatAPluginEditedOnSave() throws {
        try load(formatter)
        let (one, first) = try openEdited("one.txt")
        let (keep, _) = try openEdited("keep.txt")
        app.askSaveBeforeClosing = { _ in .save }
        app.closeOthers(keeping: keep)
        expectKept(one, first)
    }

    func testQuittingStopsForATabThatAPluginEditedOnSave() throws {
        try load(formatter)
        let (document, file) = try openEdited("a.txt")
        try need(app.documents.filter(\.isDirty).count == 1, "another tab is dirty too")
        app.askSaveBeforeClosing = { _ in .save }
        expect(app.handleTermination() == .terminateCancel, true, "the quit stops")
        expectKept(document, file)
    }

    /// Controls: without an edit in the event, or without a save, nothing holds the tab.
    func testClosingAfterASaveThatAPluginOnlyHeardClosesTheTab() throws {
        try load(reader)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        expect(contents(file), "edited", "the user's text is saved")
        expect(ownTabs.count, 0, "the tab closes")
    }

    func testClosingWithoutSavingClosesTheTab() throws {
        try load(formatter)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .dontSave }
        app.requestClose(document)
        expect(contents(file), "saved", "nothing is written")
        expect(ownTabs.count, 0, "the tab closes")
    }

    func testQuittingWithoutAPluginEditGoesOn() throws {
        try load(reader)
        let (_, file) = try openEdited("a.txt")
        try need(app.documents.filter(\.isDirty).count == 1, "another tab is dirty too")
        app.askSaveBeforeClosing = { _ in .save }
        expect(app.handleTermination() == .terminateNow, true, "the quit goes on")
        expect(contents(file), "edited", "the user's text is saved")
    }
}
