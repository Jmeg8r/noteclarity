import Foundation

/// Copies the plugins shipped inside the app into the user's Plugins folder.
struct BundledPluginSeeder {
    enum Action: Equatable {
        case installed
        case updated(previousIdentity: String?)
        case keptModified
    }

    struct Change: Equatable {
        let directory: URL
        let action: Action
    }

    let source: URL
    let destination: URL
    var earlierReleases: [String: Set<String>] = [:]

    func run() -> [Change] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)) ?? []
        return items.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { item in
            var isDirectory: ObjCBool = false
            fm.fileExists(atPath: item.path, isDirectory: &isDirectory)
            let target = destination.appendingPathComponent(item.lastPathComponent)
            guard isDirectory.boolValue, !fm.fileExists(atPath: target.path) else { return nil }
            do {
                try fm.copyItem(at: item, to: target)
                return Change(directory: target, action: .installed)
            } catch {
                NSLog("[NoteClarity] plugin seed failed for %@: %@", item.lastPathComponent, error.localizedDescription)
                return nil
            }
        }
    }
}
