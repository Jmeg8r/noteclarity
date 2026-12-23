import Foundation

/// Writes a document without disturbing what the user did not edit: a symlink
/// stays a link, hard-linked names stay together, and permissions and extended
/// attributes (Finder tags) survive.
enum FileSaver {
    /// The system's own limit on how many links one path may pass through.
    private static let maxLinkDepth = Int(MAXSYMLINKS)

    enum SaveError: LocalizedError {
        case readOnly(String)
        case damaged(String, underlying: Error)

        var errorDescription: String? {
            switch self {
            case .readOnly(let name):
                return "“\(name)” is read-only. Use Save As to keep your changes in another file."
            case .damaged(let name, let underlying):
                return "“\(name)” may be damaged: \(underlying.localizedDescription) Your text is still open here; use Save As to keep it."
            }
        }
    }

    /// The file a path really names, resolved by the system so that `..` after
    /// a linked folder means what it means on disk. A link whose target does
    /// not exist is followed too, so saving can recreate it.
    static func target(of url: URL) throws -> URL {
        if let existing = realPath(url.path) { return URL(fileURLWithPath: existing) }
        var path = url.path
        for _ in 0...maxLinkDepth {
            guard let folder = realPath((path as NSString).deletingLastPathComponent) else {
                throw POSIXError(.ENOENT)
            }
            let resolved = (folder as NSString).appendingPathComponent((path as NSString).lastPathComponent)
            guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: resolved) else {
                return URL(fileURLWithPath: resolved)
            }
            path = next.hasPrefix("/") ? next : folder + "/" + next
        }
        throw POSIXError(.ELOOP)
    }

    /// True for one path, or for two names of one file (hard links).
    static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        if a.path == b.path { return true }
        var first = stat(), second = stat()
        guard stat(a.path, &first) == 0, stat(b.path, &second) == 0 else { return false }
        return first.st_dev == second.st_dev && first.st_ino == second.st_ino
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// `target` must already be resolved with `target(of:)`.
    static func write(_ data: Data, to target: URL,
                      copyMetadata: (URL, URL) -> Bool = Self.copyMetadata) throws {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: target.path) else {
            try data.write(to: target, options: .atomic)
            return
        }
        // Renaming over a read-only file would succeed, so check first.
        guard access(target.path, W_OK) == 0 else { throw SaveError.readOnly(target.lastPathComponent) }
        if (attributes[.referenceCount] as? Int ?? 1) > 1 {
            try overwrite(target, with: data)
        } else {
            try replace(target, with: data, copyMetadata: copyMetadata)
        }
    }

    /// Rewrites the file itself, for when renaming a new one into place would
    /// detach hard links or lose metadata. Tries to put the old bytes back on failure.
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
                try handle.synchronize()
            } catch {
                throw SaveError.damaged(target.lastPathComponent, underlying: error)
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
        guard copyMetadata(target, replacement) else {
            try overwrite(target, with: data)
            return
        }
        // The copied metadata includes the old modification date.
        utimes(replacement.path, nil)
        guard rename(replacement.path, target.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
