import JavaScriptCore
import XCTest
@testable import NoteClarity

/// What happens to an edit a plugin makes in its `document.saved` event when the save came
/// from a close or quit question.
final class PluginEditOnCloseTests: XCTestCase {
    private struct Prerequisite: Error, CustomStringConvertible { let description: String }

    private let app = AppState.shared
    private let pluginID = "nc.fixture.saved"
    private let enabledKey = "nc.plugin.enabled"
    /// Every preference that loading the plugin or opening a file writes.
    private var preferenceKeys: [String] { [enabledKey, "nc.plugin.grants.v2", "nc.pluginFolderIDs", "nc.recentFiles"] }
    /// Set last in setup. nil means setup failed, and teardown has nothing of its own to undo.
    private var folder: URL?
    private var originalPluginsDirectory: URL!
    private var originalAskSave: ((Document) -> AppState.SaveChoice)!
    private var preferences: [String: Any] = [:]
    private var recentFiles: [String] = []
    /// The app's own tabs are set aside, so that a test sees and closes only its own.
    private var tabs: (documents: [Document], active: UUID?) = ([], nil)
    private var panels = (sidebar: true, right: false, bottom: false)
    private var find: (options: SearchOptions, scope: NSRange?, zeroLength: Int?)!
    private var shown: Set<UUID> = []
    /// How often the plugin heard the saved event, and what else happens at that moment.
    private var heard = 0
    private var onSaved: (() -> Void)?

    /// Adds one line the first time a text is saved, as a formatter would, and none after that.
    private let formatter = """
        module.exports.activate = function () {
            noteclarity.events.on("document.saved", function () {
                heard();
                var text = noteclarity.editor.getText();
                if (text.indexOf("by plugin") < 0) { noteclarity.editor.setText(text + "\\nby plugin"); }
            });
        };
        """
    /// Hears the same event and only reads.
    private let reader = """
        module.exports.activate = function () {
            noteclarity.events.on("document.saved", function () { heard(); noteclarity.editor.getText(); });
        };
        """

    override func setUpWithError() throws {
        try need(AppProfile.isIsolated, "NOTECLARITY_SUPPORT_DIR is not set, so this would touch the real profile")
        try need(app.plugins.instances.isEmpty, "another plugin is loaded")
        let created = FileManager.default.temporaryDirectory.appendingPathComponent("nc-plugin-close-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: created.appendingPathComponent("plugins"), withIntermediateDirectories: true)
        originalPluginsDirectory = PluginManager.pluginsDirectory
        originalAskSave = app.askSaveBeforeClosing
        for key in preferenceKeys { preferences[key] = AppProfile.defaults.object(forKey: key) }
        recentFiles = app.recentFiles
        tabs = (app.documents, app.activeID)
        panels = (app.sidebarVisible, app.rightPanelVisible, app.bottomPanelVisible)
        find = (app.findState.options, app.findState.scopeRange, app.findState.lastZeroLengthMatchLocation)
        shown = Set(app.toasts.map(\.id))
        folder = try FileSaver.target(of: created)
        PluginManager.pluginsDirectory = folder!.appendingPathComponent("plugins")
        app.documents = []
        app.newDocument()
    }

    override func tearDownWithError() throws {
        guard let folder else { return }
        app.plugins.unloadAll()
        app.askSaveBeforeClosing = originalAskSave
        for document in app.documents { document.fileWatcher = nil }
        app.documents = tabs.documents
        if let active = tabs.documents.first(where: { $0.id == tabs.active }) { app.activate(active) }
        PluginManager.pluginsDirectory = originalPluginsDirectory
        restorePreferences()   // the enabled plugins, for the scan
        app.plugins.scan()
        restorePreferences()   // the scan writes the folder IDs
        app.recentFiles = recentFiles
        (app.sidebarVisible, app.rightPanelVisible, app.bottomPanelVisible) = panels
        // After the tab is active again: a change of tab clears the Find state.
        app.findState.options = find.options
        app.findState.scopeRange = find.scope
        app.findState.lastZeroLengthMatchLocation = find.zeroLength
        // So that the session on disk names no file or draft of this test.
        app.saveSession()
        app.toasts.removeAll { !shown.contains($0.id) }
        try FileManager.default.removeItem(at: folder)
    }

    private func restorePreferences() {
        for key in preferenceKeys {
            if let value = preferences[key] {
                AppProfile.defaults.set(value, forKey: key)
            } else {
                AppProfile.defaults.removeObject(forKey: key)
            }
        }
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

    /// Loads a plugin with the approval already given, so that no question is asked.
    private func load(_ source: String) throws {
        let home = PluginManager.pluginsDirectory.appendingPathComponent(pluginID)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let main = home.appendingPathComponent("main.js")
        try Data(source.utf8).write(to: main)
        let permissions = ["editor.read", "editor.write"]
        let manifest: [String: Any] = ["id": pluginID, "name": "Fixture", "version": "1.0.0", "apiVersion": "1.0",
                                       "main": "main.js", "permissions": permissions]
        try JSONSerialization.data(withJSONObject: manifest).write(to: home.appendingPathComponent("plugin.json"))
        app.plugins.scan()
        let record = try XCTUnwrap(app.plugins.records.first { $0.manifest.id == pluginID })
        let validated = try XCTUnwrap(record.validated)
        let identity = try XCTUnwrap(PluginIdentity.digest(directory: validated.directory, mainURL: validated.mainURL))
        app.plugins.grantStore.setGrant(PluginGrant(permissions: Set(permissions), identity: identity), for: pluginID)
        app.plugins.setEnabled(record.id, true)
        let context = try XCTUnwrap(app.plugins.instances[pluginID]?.context)
        let hear: @convention(block) () -> Void = { [unowned self] in heard += 1; onSaved?() }
        context.setObject(hear, forKeyedSubscript: "heard" as NSString)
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
        expect(isTold(file, "counts as unsaved again"), true, "a message says why", line: line)
    }

    private func isTold(_ file: URL, _ text: String) -> Bool {
        app.toasts.contains { !shown.contains($0.id) && $0.text.contains(file.lastPathComponent) && $0.text.contains(text) }
    }

    // MARK: P2-30

    func testClosingKeepsATabThatAPluginEditedOnSave() throws {
        try load(formatter)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        expectKept(document, file)
        try need(heard == 1, "the plugin did not hear the first save")
        guard app.documents.contains(where: { $0.id == document.id }) else { return }
        // The plugin has nothing left to add, so the same answer now closes the tab.
        app.requestClose(document)
        expect(contents(file), "edited\nby plugin", "a second close saves the plugin's edit")
        expect(ownTabs.count, 0, "and closes the tab")
        try need(heard == 2, "the plugin did not hear the second save")
    }

    func testClosingOthersKeepsATabThatAPluginEditedOnSave() throws {
        try load(formatter)
        let (one, first) = try openEdited("one.txt")
        let (keep, kept) = try openEdited("keep.txt")
        var asked: [UUID] = []
        app.askSaveBeforeClosing = { asked.append($0.id); return .save }
        app.closeOthers(keeping: keep)
        try need(asked == [one.id], "the question was not asked once, about the other tab")
        expectKept(one, first)
        expect(Set(app.documents.map(\.id)), [one.id, keep.id], "both tabs are open")
        try need(keep.currentText == "edited" && keep.isDirty && contents(kept) == "saved", "the kept tab was touched")
    }

    func testQuittingStopsForATabThatAPluginEditedOnSave() throws {
        try load(formatter)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .save }
        expect(app.handleTermination() == .terminateCancel, true, "the quit stops")
        expectKept(document, file)
    }

    /// The tab also stays open if its file goes away just after the save. The message must say
    /// that, and not speak of a change to the text.
    func testClosingKeepsATabWhoseFileWentAwayAfterTheSave() throws {
        try load(reader)
        let (document, file) = try openEdited("a.txt")
        onSaved = { [app] in
            try? FileManager.default.removeItem(at: file)
            app.recheckAllDocumentsForExternalChanges()
        }
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        try need(heard == 1 && document.fileState == .missing, "the file did not go away during the save")
        expect(ownTabs.map(\.currentText), ["edited"], "the tab stays open with its text")
        expect(document.isDirty, true, "the text counts as unsaved, so it is backed up")
        expect(isTold(file, "cannot be found"), true, "a message says that the file was not found")
        expect(isTold(file, "counts as unsaved again"), false, "no message speaks of a change")
    }

    /// Controls: without an edit in the event, or without a save, nothing holds the tab.
    func testClosingAfterASaveThatAPluginOnlyHeardClosesTheTab() throws {
        try load(reader)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .save }
        app.requestClose(document)
        try need(heard == 1, "the plugin did not hear the save")
        expect(contents(file), "edited", "the user's text is saved")
        expect(ownTabs.count, 0, "the tab closes")
    }

    func testClosingWithoutSavingClosesTheTab() throws {
        try load(formatter)
        let (document, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .dontSave }
        app.requestClose(document)
        try need(heard == 0, "something was saved")
        expect(contents(file), "saved", "nothing is written")
        expect(ownTabs.count, 0, "the tab closes")
    }

    func testQuittingWithoutAPluginEditGoesOn() throws {
        try load(reader)
        let (_, file) = try openEdited("a.txt")
        app.askSaveBeforeClosing = { _ in .save }
        expect(app.handleTermination() == .terminateNow, true, "the quit goes on")
        try need(heard == 1, "the plugin did not hear the save")
        expect(contents(file), "edited", "the user's text is saved")
    }
}
