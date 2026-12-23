import CryptoKit
import Foundation

/// Installs the plugins shipped inside the app into the user's Plugins folder
/// and keeps untouched copies current. A copy the user deleted stays deleted,
/// and a copy the user edited is never overwritten.
struct BundledPluginSeeder {
    enum Action: Equatable {
        case installed
        /// `previousIdentity` is the replaced copy's grant digest, so the caller
        /// can carry a grant over only if it covered exactly that code.
        case updated(previousIdentity: String?)
        /// A newer version exists but the user's edited copy was left alone.
        case keptModified
    }

    struct Change: Equatable {
        let directory: URL
        let action: Action
    }

    private struct Record: Codable, Equatable {
        /// Digest of the copy this app installed; nil if it was never ours.
        var installed: String?
        /// Bundled digest the user was already told about.
        var declined: String?
    }

    /// Lives inside the Plugins folder so emptying that folder is still a clean
    /// slate that reinstalls everything.
    static let recordName = ".bundled-plugins.json"

    let source: URL
    let destination: URL
    /// Digests of copies installed before this record existed.
    var earlierReleases: [String: Set<String>] = Self.releasesBeforeRecords

    func run() -> [Change] {
        let fm = FileManager.default
        let before = readRecords()
        var records = before
        var changes: [Change] = []
        let items = (try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)) ?? []
        for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            var isDirectory: ObjCBool = false
            fm.fileExists(atPath: item.path, isDirectory: &isDirectory)
            guard isDirectory.boolValue else { continue }
            let name = item.lastPathComponent
            do {
                if let action = try sync(item, name: name, record: &records[name]) {
                    changes.append(Change(directory: destination.appendingPathComponent(name), action: action))
                }
            } catch {
                NSLog("[NoteClarity] plugin seed failed for %@: %@", name, error.localizedDescription)
            }
        }
        if records != before { writeRecords(records) }
        return changes
    }

    private func sync(_ item: URL, name: String, record: inout Record?) throws -> Action? {
        let fm = FileManager.default
        let target = destination.appendingPathComponent(name)
        let bundled = try Self.digest(of: item)

        guard fm.fileExists(atPath: target.path) else {
            guard record == nil else { return nil }   // deleted by the user
            try fm.copyItem(at: item, to: target)
            record = Record(installed: bundled)
            return .installed
        }

        let current = try Self.digest(of: target)
        if current == bundled {
            record = Record(installed: bundled)
            return nil
        }
        if current == record?.installed || earlierReleases[name]?.contains(current) == true {
            let previous = Self.identity(of: target)
            let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                     appropriateFor: target, create: true)
            defer { try? fm.removeItem(at: scratch) }
            let replacement = scratch.appendingPathComponent(name)
            try fm.copyItem(at: item, to: replacement)
            _ = try fm.replaceItemAt(target, withItemAt: replacement)
            record = Record(installed: bundled)
            return .updated(previousIdentity: previous)
        }
        guard record?.declined != bundled else { return nil }
        record = Record(installed: record?.installed, declined: bundled)
        return .keptModified
    }

    /// nil just means the caller has no grant to carry over and asks the user again.
    private static func identity(of directory: URL) -> String? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("plugin.json")),
              let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data)
        else { return nil }
        return PluginIdentity.digest(directory: directory, mainURL: directory.appendingPathComponent(manifest.main))
    }

    /// Covers every file, unlike `PluginIdentity`, which omits panel HTML.
    static func digest(of directory: URL) throws -> String {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: directory.path)
        var hasher = SHA256()
        for path in paths.sorted() where (path as NSString).lastPathComponent != ".DS_Store" {
            let url = directory.appendingPathComponent(path)
            let type = try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            let contents: Data
            switch type {
            case .typeDirectory: continue
            case .typeSymbolicLink:
                contents = Data("link:\(try FileManager.default.destinationOfSymbolicLink(atPath: url.path))".utf8)
            default: contents = try Data(contentsOf: url)
            }
            hasher.update(data: Data(path.utf8) + [0])
            hasher.update(data: Data(SHA256.hash(data: contents)))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private var recordURL: URL { destination.appendingPathComponent(Self.recordName) }

    private func readRecords() -> [String: Record] {
        guard FileManager.default.fileExists(atPath: recordURL.path) else { return [:] }
        do { return try JSONDecoder().decode([String: Record].self, from: Data(contentsOf: recordURL)) }
        catch {
            NSLog("[NoteClarity] bundled plugin record unreadable, starting over: %@", error.localizedDescription)
            return [:]
        }
    }

    private func writeRecords(_ records: [String: Record]) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(records).write(to: recordURL, options: .atomic)
        } catch {
            NSLog("[NoteClarity] could not save the bundled plugin record: %@", error.localizedDescription)
        }
    }

    /// Every version on `main` before the record existed (commits b117e84,
    /// b0f91fb and fd680bf). Installs from then on are recorded instead.
    private static let releasesBeforeRecords: [String: Set<String>] = [
        "com.example.docstats": [
            "e8421d97e9edc26a3712a11392959c2f2b85f09da61eae77a83f1149705beff3",
            "09f110a811dccbeec9c8ffb9c7044cdb1f9924b23745e386dd8b270b1a58ea2f",
            "60b3eca71c4179e65458bb1f2f0695215346003227c68135f162a6dfaa8f7a76",
        ],
        "com.example.jsonformatter": [
            "3eee78c2b818daafbeb85082ee8625d83726aa95d4826dfd13be5ded9349e210",
        ],
        "com.example.markdownpreview": [
            "8e70e86312061767badf927d4cec466aab93fd84af43a6d1085d4ca947f50ce5",
            "7e01c7a26d6cb023bc8f2eb7a11baf038da0671c9cc02de6c23383c3020d9eb3",
            "4dd83ec4148f84021bdfbc788dc95bbec3c79c2631639baa328366fda3f4eb40",
        ],
    ]
}
