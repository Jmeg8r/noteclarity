import Foundation

/// Writes a document without disturbing what the user did not edit: a symlink
/// stays a link, hard-linked names stay together, and permissions and extended
/// attributes (Finder tags) survive.
enum FileSaver {
    /// The system's own limit on how many links one path may pass through.
    private static let maxLinkDepth = Int(MAXSYMLINKS)

    /// The file a path really names. Unlike `resolvingSymlinksInPath`, this also
    /// follows a link whose target does not exist, so saving can recreate it.
    static func target(of url: URL) throws -> URL {
        var current = url
        for _ in 0...maxLinkDepth {
            guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: current.path) else {
                return current
            }
            current = URL(fileURLWithPath: next, relativeTo: current.deletingLastPathComponent()).absoluteURL
        }
        throw POSIXError(.ELOOP)
    }

    static func write(_ data: Data, to url: URL,
                      copyMetadata: (URL, URL) -> Bool = Self.copyMetadata) throws {
        let target = try target(of: url)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: target.path) else {
            try data.write(to: target, options: .atomic)
            return
        }
        if (attributes[.referenceCount] as? Int ?? 1) > 1 {
            try overwrite(target, with: data)
        } else {
            try replace(target, with: data, copyMetadata: copyMetadata)
        }
    }

    /// Renaming a new file into place would detach the other hard links, so
    /// this rewrites the shared file and puts the old bytes back on failure.
    private static func overwrite(_ target: URL, with data: Data) throws {
        let original = try Data(contentsOf: target)
        let handle = try FileHandle(forWritingTo: target)
        defer { try? handle.close() }
        do {
            try handle.write(contentsOf: data)
            try handle.truncate(atOffset: UInt64(data.count))
            try handle.synchronize()
        } catch {
            do {
                try handle.seek(toOffset: 0)
                try handle.write(contentsOf: original)
                try handle.truncate(atOffset: UInt64(original.count))
            } catch {
                NSLog("[NoteClarity] could not restore %@ after a failed save: %@",
                      target.lastPathComponent, error.localizedDescription)
            }
            throw error
        }
    }

    static func copyMetadata(from: URL, to: URL) -> Bool {
        copyfile(from.path, to.path, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0
    }

    private static func replace(_ target: URL, with data: Data, copyMetadata: (URL, URL) -> Bool) throws {
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: scratch) }
        let replacement = scratch.appendingPathComponent(target.lastPathComponent)
        try data.write(to: replacement)
        if !copyMetadata(target, replacement) {
            // Some volumes cannot hold all metadata; the text still has to be saved.
            NSLog("[NoteClarity] could not copy metadata of %@: %s", target.lastPathComponent, strerror(errno))
        }
        // The copied metadata includes the old modification date.
        utimes(replacement.path, nil)
        guard rename(replacement.path, target.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
