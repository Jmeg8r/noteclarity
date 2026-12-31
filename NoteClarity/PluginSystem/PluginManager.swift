import Foundation
import AppKit

/// What the plugin runtime needs from the application. Implemented by AppState.
protocol PluginHostContext: AnyObject {
    var activeEditor: EditorController? { get }
    var activeDoc: Document? { get }
    var appVersion: String { get }
    func pluginToast(_ text: String)
    func setDocumentLanguage(_ id: String) -> Bool
    func revealPanel(_ panel: PanelController)
    func panelsChanged()
}

/// Scans `~/Library/Application Support/NoteClarity/Plugins`, seeds the bundled
/// plugins on first run, and owns the loaded `PluginInstance`s.
///
/// Loading is gated on `PluginManifestValidator` (P1-02) and on an
/// identity-bound grant (P1-03): a stored grant is honored only while the
/// on-disk manifest + entry point still hash to the digest the user approved
/// AND the manifest requests exactly the granted permission set.
final class PluginManager: ObservableObject {
    static let apiVersion = "\(PluginManifestValidator.supportedAPIMajor).\(PluginManifestValidator.supportedAPIMinor)"

    weak var host: PluginHostContext?

    struct PluginRecord: Identifiable {
        let manifest: PluginManifest
        let directory: URL
        /// nil → failed validation (or duplicate ID); `loadError` says why.
        var validated: ValidatedPlugin?
        var enabled: Bool
        var granted: [String]
        var loadError: String?
        /// List identity is the directory, not the manifest ID — duplicate IDs
        /// must both be representable in the manager UI.
        var id: String { directory.path }
    }

    @Published private(set) var records: [PluginRecord] = []
    /// Bumped whenever menus/panels change so SwiftUI menus rebuild.
    @Published private(set) var contributionsVersion = 0

    /// Keyed by manifest ID; duplicates never load, so the key is unique.
    private(set) var instances: [String: PluginInstance] = [:]

    let grantStore = PluginGrantStore()

    private static let enabledKey = "nc.plugin.enabled"

    // MARK: Directories

    static var pluginsDirectory: URL = {
        let dir = AppState.supportDirectory.appendingPathComponent("Plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var pluginDataDirectory: URL = {
        let dir = AppState.supportDirectory.appendingPathComponent("PluginData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: Persistence of enable state

    private var enabledMap: [String: Bool] {
        get { AppProfile.defaults.dictionary(forKey: Self.enabledKey) as? [String: Bool] ?? [:] }
        set { AppProfile.defaults.set(newValue, forKey: Self.enabledKey) }
    }

    private func setEnabledFlag(_ pluginID: String, _ on: Bool) {
        var enabled = enabledMap
        enabled[pluginID] = on
        enabledMap = enabled
    }

    // MARK: Loading

    func loadAll() {
        seedBundledPlugins()
        scan()
        for record in records where record.enabled && record.validated != nil {
            loadInstance(recordKey: record.id)
        }
        contributionsDidChange()
    }

    func reload() {
        unloadAll()
        loadAll()
    }

    func unloadAll() {
        for instance in instances.values { instance.unload() }
        instances.removeAll()
        contributionsDidChange()
    }

    /// Installs and updates the bundled plugins (see `BundledPluginSeeder`).
    /// Bundled trust derives from the signed app resources we copy from:
    /// each installed copy is validated, digested, and granted its manifest
    /// permissions bound to that digest. Anything installed by hand still goes
    /// through the explicit permission prompt on first enable.
    private func seedBundledPlugins() {
        guard let resourceRoot = Bundle.main.resourceURL?
            .appendingPathComponent("BundledPlugins", isDirectory: true),
            FileManager.default.fileExists(atPath: resourceRoot.path)
        else { return }

        // Keep the API contract next to the plugins for community devs.
        let contract = resourceRoot.appendingPathComponent("noteclarity.d.ts")
        if FileManager.default.fileExists(atPath: contract.path) {
            let copy = Self.pluginsDirectory.appendingPathComponent("noteclarity.d.ts")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: contract, to: copy)
        }
        var seeder = BundledPluginSeeder(source: resourceRoot, destination: Self.pluginsDirectory)
        seeder.onProblem = { [weak self] message in
            DispatchQueue.main.async { self?.host?.pluginToast(message) }
        }
        applySeedChanges(seeder.run())
    }

    /// Internal so tests can drive it with a seeder pointed at scratch folders.
    func applySeedChanges(_ changes: [BundledPluginSeeder.Change]) {
        var installed: [String] = [], updated: [String] = [], kept: [String] = []
        for change in changes {
            if change.action == .keptModified {
                // An edited copy may not even parse, and still deserves the notice.
                let name = (try? Self.readManifest(in: change.directory).get())?.name
                kept.append(name ?? change.directory.lastPathComponent)
                continue
            }
            guard case .success(let manifest) = Self.readManifest(in: change.directory),
                  case .success(let validated) = PluginManifestValidator.validate(manifest, directory: change.directory),
                  let identity = PluginIdentity.digest(directory: validated.directory, mainURL: validated.mainURL)
            else {
                NSLog("[NoteClarity] seeded bundled plugin %@ failed validation; leaving disabled",
                      change.directory.lastPathComponent)
                continue
            }
            // The folder is open to editors, so it may no longer hold what the app
            // put there; approval belongs to the app's own copy only.
            guard identity == change.bundledIdentity else {
                NSLog("[NoteClarity] bundled plugin %@ was edited during installation; it needs approval",
                      change.directory.lastPathComponent)
                continue
            }
            let requested = Set(manifest.permissions ?? [])
            switch change.action {
            case .installed:
                if Self.isClaimedElsewhere(manifest.id, besides: change.directory) {
                    // Not a first install: the folder already held this plugin under
                    // another name, so switching it on and approving it is the user's call.
                    NSLog("[NoteClarity] bundled plugin %@ already has a copy in the Plugins folder; it needs approval",
                          manifest.id)
                } else if enabledMap[manifest.id] == nil {
                    setEnabledFlag(manifest.id, true)
                    grantStore.setGrant(PluginGrant(permissions: requested, identity: identity), for: manifest.id)
                }
                // Otherwise it was here before and nothing is approved or switched on. If
                // its approval was for other code, the load gate switches it off until
                // the user reviews it.
                installed.append(manifest.name)
            case .updated(let previousIdentity):
                // Carry the approval over only if it covered the replaced code and
                // the update asks for nothing new; otherwise the load gate asks again.
                if let grant = grantStore.grant(for: manifest.id), grant.identity == previousIdentity,
                   requested.isSubset(of: grant.permissions) {
                    grantStore.setGrant(PluginGrant(permissions: requested, identity: identity), for: manifest.id)
                }
                updated.append(manifest.name)
            case .keptModified:
                break   // handled above
            }
        }
        for (names, message) in [(installed, "Installed bundled plugins: "),
                                 (updated, "Updated bundled plugins: "),
                                 (kept, "The app has a different version; your edited copy was kept: ")]
        where !names.isEmpty {
            DispatchQueue.main.async { [weak self] in
                self?.host?.pluginToast(message + names.joined(separator: ", "))
            }
        }
    }

    private static func readManifest(in directory: URL) -> Result<PluginManifest, Error> {
        let manifestURL = directory.appendingPathComponent("plugin.json")
        do {
            let data = try Data(contentsOf: manifestURL)
            return .success(try JSONDecoder().decode(PluginManifest.self, from: data))
        } catch {
            return .failure(error)
        }
    }

    private struct ManifestID: Decodable { let id: String }

    /// The ID a manifest names, for one that does not decode as a whole: its
    /// top-level `id` if that can be read, else the ID this folder was last seen
    /// with. Decodes nothing but the ID, so another field cannot hide it.
    private static func readID(in directory: URL) -> String? {
        if let data = try? Data(contentsOf: directory.appendingPathComponent("plugin.json")),
           let id = try? JSONDecoder().decode(ManifestID.self, from: data).id,
           PluginPathPolicy.isValidID(id) { return id }
        return rememberedIDs[directory.lastPathComponent]
    }

    private static let rememberedIDsKey = "nc.pluginFolderIDs"

    /// The ID each plugin folder was last seen with, so a folder whose manifest
    /// is later destroyed still holds on to its ID and its stored data.
    private static var rememberedIDs: [String: String] {
        get { AppProfile.defaults.dictionary(forKey: rememberedIDsKey) as? [String: String] ?? [:] }
        set { AppProfile.defaults.set(newValue, forKey: rememberedIDsKey) }
    }

    /// True if another folder in the Plugins folder names this ID, letter case ignored.
    private static func isClaimedElsewhere(_ id: String, besides own: URL) -> Bool {
        // A folder that cannot be listed may hold a copy: no automatic approval then.
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: pluginsDirectory, includingPropertiesForKeys: nil) else { return true }
        return folders.contains { folder in
            folder.lastPathComponent != own.lastPathComponent
                && readID(in: folder)?.lowercased() == id.lowercased()
        }
    }

    /// Internal so tests can scan a scratch Plugins folder without loading anything.
    func scan() {
        let fm = FileManager.default
        let listing = try? fm.contentsOfDirectory(
            at: Self.pluginsDirectory, includingPropertiesForKeys: [.isDirectoryKey])
        let contents = listing ?? []
        var found: [PluginRecord] = []
        var unreadable: [String] = []
        /// IDs named by manifests that could not be read in full.
        var reservedOnly: [String] = []
        var seenIDs: [String: String] = [:]
        for item in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            var isDir: ObjCBool = false
            let isReachable = fm.fileExists(atPath: item.path, isDirectory: &isDir)
            if isReachable, !isDir.boolValue { continue }
            switch Self.readManifest(in: item) {
            case .failure(let error):
                // A folder known to have no manifest is no plugin. One that could not
                // be looked into may be, and keeps the ID it had.
                let hasNoManifest = isReachable
                    && BundledPluginSeeder.isAbsent(item.appendingPathComponent("plugin.json"))
                if !hasNoManifest {
                    let id = Self.readID(in: item)
                    // Worth a message only if something shows that it is a plugin.
                    if id != nil || fm.fileExists(atPath: item.appendingPathComponent("plugin.json").path) {
                        unreadable.append(item.lastPathComponent)
                    }
                    if let id {
                        reservedOnly.append(id.lowercased())
                        seenIDs[item.lastPathComponent] = id
                    }
                    NSLog("[NoteClarity] plugin manifest unreadable in %@: %@",
                          item.lastPathComponent, error.localizedDescription)
                }
            case .success(let manifest):
                if PluginPathPolicy.isValidID(manifest.id) {
                    seenIDs[item.lastPathComponent] = manifest.id
                } else if let id = Self.readID(in: item) {
                    reservedOnly.append(id.lowercased())
                    seenIDs[item.lastPathComponent] = id
                }
                var record = PluginRecord(manifest: manifest, directory: item,
                                          validated: nil, enabled: false,
                                          granted: [], loadError: nil)
                switch PluginManifestValidator.validate(manifest, directory: item) {
                case .success(let validated):
                    record.validated = validated
                    record.enabled = enabledMap[manifest.id] ?? false
                    // An approval for other permissions was not for this code.
                    let approved = grantStore.grant(for: manifest.id)?.permissions.sorted()
                        ?? grantStore.legacyPermissions(for: manifest.id) ?? []
                    record.granted = Set(approved) == Set(manifest.permissions ?? []) ? approved : []
                case .failure(let failure):
                    record.loadError = "Invalid manifest: \(failure.localizedDescription)"
                }
                found.append(record)
            }
        }

        // Duplicate IDs are rejected wholesale (P1-03): a "first wins" rule is
        // gameable by folder naming, and the winner would silently inherit the
        // loser's stored grant. Case is ignored because the ID names the storage
        // file, and the default macOS volume treats Foo.json and foo.json as one.
        // A plugin that fails validation still owns its ID and stored data.
        // So does one whose manifest only gives up its ID.
        let claims = found.map(\.manifest.id).filter(PluginPathPolicy.isValidID).map { $0.lowercased() } + reservedOnly
        let duplicated = Dictionary(grouping: claims, by: { $0 }).filter { $1.count > 1 }
        for idx in found.indices
        where found[idx].validated != nil && duplicated[found[idx].manifest.id.lowercased()] != nil {
            found[idx].validated = nil
            found[idx].enabled = false
            found[idx].loadError = "Duplicate plugin ID '\(found[idx].manifest.id)' (letter case is ignored) — not loaded. Remove the extra copy and reload."
        }

        // A listing that failed says nothing about which folders are gone.
        if listing != nil { Self.rememberedIDs = seenIDs }
        records = found.sorted { $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending }
        if !unreadable.isEmpty {
            let names = unreadable.joined(separator: ", ")
            DispatchQueue.main.async { [weak self] in
                self?.host?.pluginToast("Skipped plugin folder(s) with unreadable plugin.json: \(names)")
            }
        }
    }

    private func loadInstance(recordKey: String) {
        guard let idx = records.firstIndex(where: { $0.id == recordKey }),
              let validated = records[idx].validated
        else { return }
        let pluginID = validated.manifest.id
        guard instances[pluginID] == nil else { return }

        // Grant gate (P1-03): the stored grant must match the code on disk
        // right now AND the permission set the manifest requests today.
        guard let identity = PluginIdentity.digest(directory: validated.directory,
                                                   mainURL: validated.mainURL) else {
            markLoadFailure(idx, "Could not read plugin files to verify identity.")
            return
        }
        var grant = grantStore.grant(for: pluginID)
        if grant == nil, let legacy = grantStore.legacyPermissions(for: pluginID) {
            grant = grantStore.adoptLegacyGrant(for: pluginID, permissions: legacy, identity: identity)
        }
        let requested = Set(validated.manifest.permissions ?? [])
        guard let grant, grant.identity == identity, grant.permissions == requested else {
            markLoadFailure(idx, "Plugin code or requested permissions changed since approval — re-enable to review.")
            return
        }
        records[idx].granted = grant.permissions.sorted()

        let instance = PluginInstance(manifest: validated.manifest,
                                      directory: validated.directory,
                                      mainURL: validated.mainURL,
                                      granted: grant.permissions,
                                      manager: self)
        do {
            try instance.load()
            instances[pluginID] = instance
            records[idx].loadError = nil
        } catch {
            records[idx].loadError = error.localizedDescription
            records[idx].enabled = false
            setEnabledFlag(pluginID, false)
            host?.pluginToast("Plugin \(validated.manifest.name) failed to load: \(error.localizedDescription)")
        }
        contributionsDidChange()
    }

    private func markLoadFailure(_ idx: Int, _ message: String) {
        records[idx].loadError = message
        records[idx].enabled = false
        setEnabledFlag(records[idx].manifest.id, false)
        host?.pluginToast("Plugin \(records[idx].manifest.name): \(message)")
        contributionsDidChange()
    }

    // MARK: Enable / disable

    func isEnabled(_ recordKey: String) -> Bool {
        records.first { $0.id == recordKey }?.enabled ?? false
    }

    func setEnabled(_ recordKey: String, _ on: Bool) {
        guard let idx = records.firstIndex(where: { $0.id == recordKey }) else { return }
        guard let validated = records[idx].validated else {
            records[idx].enabled = false
            return
        }
        let pluginID = validated.manifest.id
        if on {
            guard let identity = PluginIdentity.digest(directory: validated.directory,
                                                       mainURL: validated.mainURL) else {
                markLoadFailure(idx, "Could not read plugin files to verify identity.")
                return
            }
            let requested = Set(validated.manifest.permissions ?? [])
            var grant = grantStore.grant(for: pluginID)
            if grant == nil, let legacy = grantStore.legacyPermissions(for: pluginID) {
                grant = grantStore.adoptLegacyGrant(for: pluginID, permissions: legacy, identity: identity)
            }
            let stale = grant.map { $0.identity != identity || $0.permissions != requested } ?? true
            if stale {
                guard promptForPermissions(records[idx].manifest, isRegrant: grant != nil) else {
                    records[idx].enabled = false
                    return
                }
                grantStore.setGrant(PluginGrant(permissions: requested, identity: identity), for: pluginID)
            }
            records[idx].granted = requested.sorted()
            records[idx].enabled = true
            setEnabledFlag(pluginID, true)
            loadInstance(recordKey: recordKey)
            if instances[pluginID] != nil, let doc = host?.activeDoc {
                emit(.documentOpened, [
                    "path": doc.reportedPath as Any? ?? NSNull(),
                    "language": doc.language.id,
                    "length": doc.controller?.utf16Length ?? 0,
                ])
            }
        } else {
            records[idx].enabled = false
            setEnabledFlag(pluginID, false)
            if let instance = instances.removeValue(forKey: pluginID) {
                instance.unload()
            }
            contributionsDidChange()
        }
    }

    private func promptForPermissions(_ manifest: PluginManifest, isRegrant: Bool) -> Bool {
        let alert = NSAlert()
        alert.messageText = isRegrant
            ? "“\(manifest.name)” has changed — review before enabling"
            : "Enable “\(manifest.name)”?"
        let permissions = manifest.permissions ?? []
        let list = permissions.isEmpty ? "(no permissions requested)"
            : permissions.map { "•  \($0)" }.joined(separator: "\n")
        let changeNote = isRegrant
            ? "\n\nIts code or requested permissions differ from what you previously approved."
            : ""
        alert.informativeText = "Version \(manifest.version)"
            + (manifest.author.map { " by \($0)" } ?? "")
            + changeNote
            + "\n\nThis plugin requests the following permissions:\n\n\(list)"
        alert.addButton(withTitle: "Enable")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Events / commands / contributions

    func emit(_ event: PluginEvent, _ payload: [String: Any]) {
        // Sorted for deterministic listener ordering across launches.
        for key in instances.keys.sorted() {
            instances[key]?.dispatch(event, payload)
        }
    }

    /// Menu items dispatch directly to the plugin that contributed them —
    /// another plugin registering the same command ID can never intercept.
    @discardableResult
    func executeMenuCommand(_ item: PluginMenuItem) -> Bool {
        instances[item.pluginID]?.invokeCommand(item.command) ?? false
    }

    /// `commands.execute` API path: the calling plugin's own registration wins,
    /// then remaining instances in deterministic (sorted-ID) order.
    @discardableResult
    func executeCommand(_ id: String, preferring pluginID: String? = nil) -> Bool {
        if let pluginID, let own = instances[pluginID], own.invokeCommand(id) {
            return true
        }
        for key in instances.keys.sorted() where key != pluginID {
            if let instance = instances[key], instance.invokeCommand(id) { return true }
        }
        return false
    }

    func contributionsDidChange() {
        contributionsVersion += 1
        host?.panelsChanged()
    }

    func panels(at location: PanelLocation) -> [PanelController] {
        instances.values
            .flatMap { $0.panels.values }
            .filter { $0.location == location }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    struct MenuGroup: Identifiable {
        let id: String
        let pluginName: String
        let items: [PluginMenuItem]
    }

    /// Plugins menu content: manifest-declared items (location "plugins" or
    /// unspecified) plus runtime `menu.addItem` contributions, grouped per plugin.
    var menuGroups: [MenuGroup] {
        var groups: [MenuGroup] = []
        for record in records where record.enabled {
            guard let instance = instances[record.manifest.id] else { continue }
            var items: [PluginMenuItem] = []
            let commandTitles = Dictionary(uniqueKeysWithValues:
                (record.manifest.contributes?.commands ?? []).map { ($0.id, $0.title) })
            for menu in record.manifest.contributes?.menus ?? [] where (menu.location ?? "plugins") == "plugins" {
                let title = commandTitles[menu.command] ?? menu.command
                items.append(PluginMenuItem(title: title, command: menu.command, pluginID: record.manifest.id))
            }
            for dynamic in instance.dynamicMenuItems where !items.contains(dynamic) {
                items.append(dynamic)
            }
            if !items.isEmpty {
                groups.append(MenuGroup(id: record.manifest.id, pluginName: record.manifest.name, items: items))
            }
        }
        return groups
    }

    func revealPluginsFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([Self.pluginsDirectory])
    }
}
