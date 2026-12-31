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
        /// The app has a version this copy did not start from, but the copy was
        /// edited and so was left alone.
        case keptModified
    }

    struct Change: Equatable {
        let directory: URL
        let action: Action
        /// Grant digest of the app's own copy. An approval may only be given or
        /// moved to code that still matches it.
        let bundledIdentity: String?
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
    /// Receives a sentence for the user about each thing that went wrong.
    var onProblem: (String) -> Void = { _ in }
    /// Replaceable so tests can make it fail.
    var saveRecord: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    /// Remembers, outside the Plugins folder, that the record could not be
    /// written, so the next run does not take unrecorded copies at face value.
    /// nil when the last run recorded everything; otherwise the bundled plugins
    /// that had a copy in the folder while a run could not record.
    struct FailureNote {
        var get: () -> [String]?
        var set: ([String]?) -> Void

        static let preferencesKey = "nc.bundledPluginRecordFailed"
        /// In the profile's own store, so a verification run and the real app
        /// never read or clear each other's note.
        static let inPreferences = FailureNote(
            get: { AppProfile.defaults.stringArray(forKey: preferencesKey) },
            set: { names in
                if let names { AppProfile.defaults.set(names, forKey: preferencesKey) }
                else { AppProfile.defaults.removeObject(forKey: preferencesKey) }
            })
    }
    var unrecorded: FailureNote = .inPreferences
    /// Held for a whole run, so two copies of the app take turns.
    static let lockName = ".bundled-plugins.lock"
    /// Runs between checking an installed copy and replacing it. For tests of
    /// an edit that lands in that moment.
    var beforeReplacing: (URL) -> Void = { _ in }

    /// A record that could not be written. Kept apart from other errors because
    /// it decides whether the next run may trust what it finds.
    private struct RecordNotWritten: LocalizedError {
        let underlying: Error
        var errorDescription: String? { underlying.localizedDescription }
    }

    func run() -> [Change] {
        let fm = FileManager.default
        let items: [URL]
        do {
            items = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                .filter { item in
                    var isDirectory: ObjCBool = false
                    return fm.fileExists(atPath: item.path, isDirectory: &isDirectory) && isDirectory.boolValue
                }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            // Nothing was looked at, so nothing is concluded and the note stays.
            onProblem("Could not read the bundled plugins: \(error.localizedDescription)")
            return []
        }
        func present() -> [String] {
            items.map(\.lastPathComponent).filter { !Self.isAbsent(destination.appendingPathComponent($0)) }
        }
        // One run at a time per Plugins folder: a second copy of the app would
        // otherwise decide from what the first is about to change.
        let lock = open(destination.appendingPathComponent(Self.lockName).path, O_CREAT | O_RDWR, 0o644)
        guard lock >= 0, flock(lock, LOCK_EX) == 0 else {
            if lock >= 0 { close(lock) }
            // A folder that cannot be locked cannot be recorded in either.
            unrecorded.set(Set(unrecorded.get() ?? []).union(present()).sorted())
            onProblem("Could not check the bundled plugins: the Plugins folder could not be locked.")
            return []
        }
        defer {
            flock(lock, LOCK_UN)
            close(lock)
        }
        let saved = readRecords()
        let note = unrecorded.get()
        // After a run that could not record what it saw, nothing found is taken at
        // face value: neither a record nor a match with an earlier release says a
        // copy is still the one the app put there.
        let trust = Trust(recordIsDamaged: saved == nil, afterFailure: note != nil, seenUnrecorded: Set(note ?? []))
        let presentAtStart = present()
        var records = saved ?? [:]
        var changes: [Change] = []
        var isComplete = true
        var recordFailed = false
        for item in items {
            let name = item.lastPathComponent
            do {
                if let action = try sync(item, name: name, records: &records, trust: trust) {
                    changes.append(Change(directory: destination.appendingPathComponent(name), action: action,
                                          bundledIdentity: Self.identity(of: item)))
                }
            } catch {
                isComplete = false
                if error is RecordNotWritten { recordFailed = true }
                // A copy that cannot be checked still exists, so deleting it later
                // must not look like a first run.
                // Nor may a record being rebuilt leave out a plugin it could not check.
                if records[name] == nil,
                   trust.isUnreliable || !Self.isAbsent(destination.appendingPathComponent(name)) {
                    records[name] = Record()
                }
                NSLog("[NoteClarity] plugin seed failed for %@: %@", name, error.localizedDescription)
                onProblem("Could not check the bundled plugin \(name): \(error.localizedDescription)")
            }
        }
        do { try writeRecords(records) } catch {
            recordFailed = true
            NSLog("[NoteClarity] could not save the bundled plugin record: %@", error.localizedDescription)
            onProblem("Could not record the bundled plugins: \(error.localizedDescription)")
        }
        if recordFailed {
            // Which plugins had a copy here that no record describes.
            unrecorded.set(Set(note ?? []).union(presentAtStart).union(present()).sorted())
        } else if isComplete {
            // Every plugin was checked and what was decided is on record.
            unrecorded.set(nil)
        }
        return changes
    }

    private struct Trust {
        let recordIsDamaged: Bool
        let afterFailure: Bool
        /// Bundled plugins that had a copy here while a run could not record.
        let seenUnrecorded: Set<String>
        var isUnreliable: Bool { recordIsDamaged || afterFailure }
    }

    /// A record is always on disk before a plugin is installed or replaced, so
    /// a later deletion can never look like a first run.
    private func sync(_ item: URL, name: String, records: inout [String: Record],
                      trust: Trust) throws -> Action? {
        let fm = FileManager.default
        let target = destination.appendingPathComponent(name)
        let bundled = try Self.digest(of: item)
        let record = records[name]

        guard !Self.isAbsent(target) else {
            if let record {
                // Deleted by the user. An unreliable record must not come back to
                // vouch for whatever copy appears here later.
                if trust.isUnreliable, record.installed != nil {
                    records[name] = Record(installed: nil, declined: record.declined)
                }
                return nil
            }
            if trust.recordIsDamaged || trust.seenUnrecorded.contains(name) {
                // Cannot tell "deleted" from "never installed"; do not resurrect.
                records[name] = Record()
                return nil
            }
            try withScratchCopy(of: item, beside: target) { copy, _ in
                var planned = records
                planned[name] = Record(installed: bundled)
                try writeRecords(planned)
                try fm.moveItem(at: copy, to: target)
            }
            records[name] = Record(installed: bundled)
            return .installed
        }

        // Throws for a copy that cannot be opened. `digest` would take a link to one
        // for an empty folder, and so for an edit.
        _ = try fm.contentsOfDirectory(atPath: target.path)
        let current = try Self.digest(of: target)
        if current == bundled {
            records[name] = Record(installed: bundled)
            return nil
        }
        // Once a record exists it alone says which copy is ours: a user may have
        // put an older release back on purpose.
        let isUntouched = !trust.isUnreliable
            && (record.map { $0.installed == current } ?? (earlierReleases[name]?.contains(current) == true))
        if isUntouched {
            let previous = Self.identity(of: target)
            // Claims neither version until the outcome is known: if this pass never
            // gets to record it, whatever is there next time is left alone.
            records[name] = Record()
            let swapped: Bool
            do {
                try writeRecords(records)
                swapped = try withScratchCopy(of: item, beside: target) { copy, scratch in
                    beforeReplacing(target)
                    return try swap(target, for: copy, ifStill: current, scratch: scratch)
                }
            } catch {
                records[name] = Record(installed: current)
                throw error
            }
            // What was there when the update gave way is someone's edit, not ours.
            records[name] = swapped ? Record(installed: bundled) : Record(installed: nil, declined: bundled)
            return swapped ? .updated(previousIdentity: previous) : .keptModified
        }
        if trust.isUnreliable, record?.installed != nil {
            // The record may name a version the user has gone back to on purpose.
            records[name] = Record(installed: nil, declined: record?.declined)
        }
        guard record?.installed != bundled, record?.declined != bundled else { return nil }
        records[name] = Record(installed: trust.isUnreliable ? nil : record?.installed, declined: bundled)
        return .keptModified
    }

    private func withScratchCopy<T>(of item: URL, beside target: URL,
                                    _ body: (_ copy: URL, _ scratch: URL) throws -> T) throws -> T {
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: target, create: true)
        // `swap` leaves the user's copy here only if it could not be put back.
        defer { if !fm.fileExists(atPath: Self.previousCopy(in: scratch).path) { try? fm.removeItem(at: scratch) } }
        let copy = scratch.appendingPathComponent(target.lastPathComponent)
        try fm.copyItem(at: item, to: copy)
        return try body(copy, scratch)
    }

    private static func previousCopy(in scratch: URL) -> URL { scratch.appendingPathComponent("previous") }

    /// Moves the installed copy aside before checking it, so an edit saved after
    /// the first check is seen here and put back. False if that happened.
    private func swap(_ target: URL, for copy: URL, ifStill digest: String, scratch: URL) throws -> Bool {
        let fm = FileManager.default
        let previous = Self.previousCopy(in: scratch)
        try fm.moveItem(at: target, to: previous)
        do {
            guard try Self.digest(of: previous) == digest else {
                try fm.moveItem(at: previous, to: target)
                return false
            }
            try fm.moveItem(at: copy, to: target)
        } catch {
            do { if fm.fileExists(atPath: previous.path) { try fm.moveItem(at: previous, to: target) } }
            catch { onProblem("Could not put back your copy of \(target.lastPathComponent). It is in \(previous.path)") }
            throw error
        }
        // The update is live; a leftover copy must not make it look failed.
        do { try fm.removeItem(at: previous) } catch {
            NSLog("[NoteClarity] could not delete the replaced plugin at %@: %@", previous.path, error.localizedDescription)
        }
        return true
    }

    /// nil just means the caller has no grant to carry over and asks the user again.
    private static func identity(of directory: URL) -> String? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("plugin.json")),
              let manifest = try? JSONDecoder().decode(PluginManifest.self, from: data)
        else { return nil }
        return PluginIdentity.digest(directory: directory, mainURL: directory.appendingPathComponent(manifest.main))
    }

    /// True only if the system says nothing has this name. `fileExists` also says
    /// no when it was not allowed to look, or when a link leads nowhere.
    static func isAbsent(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) != 0 && errno == ENOENT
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

    /// nil when a record exists but cannot be read.
    private func readRecords() -> [String: Record]? {
        guard FileManager.default.fileExists(atPath: recordURL.path) else { return [:] }
        do { return try JSONDecoder().decode([String: Record].self, from: Data(contentsOf: recordURL)) }
        catch {
            NSLog("[NoteClarity] bundled plugin record unreadable, rebuilding it: %@", error.localizedDescription)
            return nil
        }
    }

    private func writeRecords(_ records: [String: Record]) throws {
        guard records != readRecords() else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try saveRecord(encoder.encode(records), recordURL) } catch {
            throw RecordNotWritten(underlying: error)
        }
    }

    /// Every version on `main` before the record existed (commits b117e84,
    /// b0f91fb, fd680bf and 22f7faa). Installs from then on are recorded instead.
    private static let releasesBeforeRecords: [String: Set<String>] = [
        "com.example.docstats": [
            "e8421d97e9edc26a3712a11392959c2f2b85f09da61eae77a83f1149705beff3",
            "09f110a811dccbeec9c8ffb9c7044cdb1f9924b23745e386dd8b270b1a58ea2f",
            "60b3eca71c4179e65458bb1f2f0695215346003227c68135f162a6dfaa8f7a76",
            "1c847f23950b9e9bbd71a1195e5e4b58eaf11a6563774e6230c9bf848798b246",
        ],
        "com.example.jsonformatter": [
            "3eee78c2b818daafbeb85082ee8625d83726aa95d4826dfd13be5ded9349e210",
            "c49d10e86f3b72edffd18856cb7b2a0cf4102f85a99aaea4c66f5d9d13192318",
        ],
        "com.example.markdownpreview": [
            "8e70e86312061767badf927d4cec466aab93fd84af43a6d1085d4ca947f50ce5",
            "7e01c7a26d6cb023bc8f2eb7a11baf038da0671c9cc02de6c23383c3020d9eb3",
            "4dd83ec4148f84021bdfbc788dc95bbec3c79c2631639baa328366fda3f4eb40",
            "a7d37d31243a25980b75bcd549b06b0d05d56934192b9d1fd4204c2fd0e2a1f5",
        ],
    ]
}
