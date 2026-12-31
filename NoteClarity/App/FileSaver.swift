import CryptoKit
import Foundation

/// Which file or folder this is, whatever it is called. Inode numbers repeat
/// across volumes, so the device is part of it.
struct FileIdentity: Codable, Equatable {
    let device: Int32
    let inode: UInt64

    init(device: Int32, inode: UInt64) {
        self.device = device
        self.inode = inode
    }

    init(_ info: stat) {
        self.init(device: info.st_dev, inode: info.st_ino)
    }
}

/// What a file looked like at one moment. A different stamp at the same path
/// means it was edited, relinked, locked or swapped for another file since.
struct FileStamp: Codable, Equatable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let seconds: Int
    let nanoseconds: Int
    let mode: UInt16
    let links: UInt16

    var identity: FileIdentity { FileIdentity(device: device, inode: inode) }

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
        mode = info.st_mode
        links = info.st_nlink
    }

    /// Describes the entry at a resolved path itself, so a link put there since
    /// is a change even if it leads to the same file. nil only when nothing is
    /// there; throws when that cannot be established.
    static func of(_ url: URL) throws -> FileStamp? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return FileStamp(info) }
        guard errno == ENOENT else { throw FileSaver.systemError() }
        return nil
    }
}

/// A file's stamp and contents as last read or written. The stamp is the cheap
/// test for "maybe changed"; the digest says whether the bytes really did.
struct DiskVersion: Codable, Equatable {
    let stamp: FileStamp
    let digest: String

    init(stamp: FileStamp, data: Data) {
        self.init(stamp: stamp, digest: Self.hex(SHA256.hash(data: data)))
    }

    init(stamp: FileStamp, digest: String) {
        self.stamp = stamp
        self.digest = digest
    }

    static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Writes a document without disturbing what the user did not edit: a symlink
/// stays a link, hard-linked names stay together, permissions and extended
/// attributes (Finder tags) survive, and a file that is not the version the
/// caller saw is left alone. What other programs do in the instant between
/// the last check and the write is not covered.
enum FileSaver {
    /// The system's own limit on how many links one path may pass through.
    private static let maxLinkDepth = Int(MAXSYMLINKS)

    enum SaveError: LocalizedError {
        case readOnly(String)
        case changed(String)
        case damaged(String, underlying: Error)
        case lost(String)

        var errorDescription: String? {
            switch self {
            case .readOnly(let name):
                return "“\(name)” is read-only. Use Save As to keep your changes in another file."
            case .changed(let name):
                return "“\(name)” changed on disk during the save, so it was left alone. Save again to review the change."
            case .lost(let name):
                return "The save to “\(name)” could not be confirmed: the file was changed, replaced or became unreachable while it was written. Your text is still open here; save again."
            case .damaged(let name, let underlying):
                return "“\(name)” may be damaged: \(underlying.localizedDescription) Your text is still open here; use Save As to keep it."
            }
        }
    }

    static func systemError() -> Error { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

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
        // By bytes first: Swift counts two spellings of an accented letter as equal, and
        // some disks keep a file for each.
        if a.path.utf8.elementsEqual(b.path.utf8) { return true }
        var first = stat(), second = stat()
        guard stat(a.path, &first) == 0, stat(b.path, &second) == 0 else { return a.path == b.path }
        return first.st_dev == second.st_dev && first.st_ino == second.st_ino
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The stamp and contents of the file at a resolved path, read in pieces so
    /// its size does not matter. nil when nothing is there. A link there is an
    /// error: the path was resolved, so it was put there since.
    static func version(of file: URL) throws -> DiskVersion? {
        let fd = file.path.withCString { Darwin.open($0, O_RDONLY | O_NONBLOCK | O_NOFOLLOW) }
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw systemError()
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw systemError() }
        guard info.st_mode & S_IFMT == S_IFREG else { throw POSIXError(.EFTYPE) }
        return DiskVersion(stamp: FileStamp(info), digest: try digest(of: handle))
    }

    private static let digestChunk = 1 << 20

    private static func digest(of handle: FileHandle) throws -> String {
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: digestChunk), !chunk.isEmpty { hasher.update(data: chunk) }
        return DiskVersion.hex(hasher.finalize())
    }

    /// The folder a resolved path sits in, so a save can tell if another folder
    /// has taken its place.
    static func folder(of file: URL) throws -> FileIdentity {
        var info = stat()
        guard stat(file.deletingLastPathComponent().path, &info) == 0 else { throw systemError() }
        return FileIdentity(info)
    }

    /// `target` must already be resolved with `target(of:)`. `expected` is the
    /// file as the caller last saw it, nil for "nothing there"; anything else on
    /// disk stops the save. `digest` is the contents the caller saw there; nil
    /// skips that comparison. `folder` is the folder the caller saw the file in;
    /// nil skips that comparison. Returns the stamp of what was written.
    ///
    /// The folder is opened once, and the file is opened and renamed over
    /// through that folder handle, so a folder swapped in at the same path
    /// gets nothing. Two steps still go by path: copying the old file's
    /// metadata onto the replacement, and writing the replacement itself.
    static func write(_ data: Data, to target: URL, expecting expected: FileStamp?,
                      digest: String? = nil, folder: FileIdentity? = nil,
                      copyMetadata: (URL, URL) -> Bool = Self.copyMetadata,
                      afterStaging: () -> Void = {},
                      duringInPlaceWrite: () -> Void = {}) throws -> FileStamp {
        let name = target.lastPathComponent
        let directory = target.deletingLastPathComponent().path.withCString {
            Darwin.open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        }
        // A link where the resolved folder was means it was swapped just now.
        guard directory >= 0 else { throw errno == ELOOP ? SaveError.changed(name) : systemError() }
        defer { close(directory) }
        var info = stat()
        guard fstat(directory, &info) == 0 else { throw systemError() }
        if let folder, FileIdentity(info) != folder { throw SaveError.changed(name) }

        guard let expected else { return try create(name, in: directory, beside: target, with: data) }
        let existing = try Existing(name, in: directory, expecting: expected, digest: digest)
        defer { existing.close() }
        if expected.links > 1 {
            return try overwrite(existing, beside: target, with: data, duringWrite: duringInPlaceWrite)
        }
        return try withScratch(for: target) { scratch in
            let replacement = scratch.appendingPathComponent(name)
            try data.write(to: replacement)
            afterStaging()
            guard copyMetadata(target, replacement) else {
                return try overwrite(existing, beside: target, with: data, duringWrite: duringInPlaceWrite)
            }
            // The copied metadata includes the old modification date.
            utimes(replacement.path, nil)
            guard let written = try FileStamp.of(replacement) else { throw POSIXError(.ENOENT) }
            // Last, so that staging time is covered: a rename would also go
            // through for a file that has been made read-only since.
            try existing.requireUntouched()
            guard renameat(AT_FDCWD, replacement.path, directory, name) == 0 else { throw systemError() }
            // The rename keeps the replacement's inode and date, so its stamp stays valid.
            return written
        }
    }

    /// The file a save is about to replace: opened once, compared with what the
    /// caller saw, and watched through its change time from then on. That time
    /// moves on any change to contents, permissions, tags or access lists and
    /// cannot be put back, which a modification date can.
    private struct Existing {
        let name: String
        let directory: Int32
        let descriptor: Int32
        let expected: FileStamp
        private let changeTime: [Int]

        init(_ name: String, in directory: Int32, expecting expected: FileStamp, digest: String?) throws {
            self.name = name
            self.directory = directory
            self.expected = expected
            descriptor = openat(directory, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
            // Gone, or a link put where the file was: not what the caller saw.
            guard descriptor >= 0 else {
                throw errno == ENOENT || errno == ELOOP ? SaveError.changed(name) : FileSaver.systemError()
            }
            do {
                var info = stat()
                guard fstat(descriptor, &info) == 0 else { throw FileSaver.systemError() }
                guard FileStamp(info) == expected else { throw SaveError.changed(name) }
                changeTime = Self.changeTime(info)
                if let digest {
                    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
                    guard try FileSaver.digest(of: handle) == digest else { throw SaveError.changed(name) }
                }
                try requireUntouched()
            } catch {
                Darwin.close(descriptor)
                throw error
            }
        }

        func close() { Darwin.close(descriptor) }

        private static func changeTime(_ info: stat) -> [Int] {
            [info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec]
        }

        /// The name still leads to this file, nothing about the file has changed
        /// since it was opened here, and it may still be written.
        func requireUntouched() throws {
            var info = stat()
            guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                throw errno == ENOENT ? SaveError.changed(name) : FileSaver.systemError()
            }
            guard FileStamp(info) == expected, Self.changeTime(info) == changeTime else {
                throw SaveError.changed(name)
            }
            // Renaming over a read-only file would succeed, so check here.
            guard faccessat(directory, name, W_OK, 0) == 0 else { throw SaveError.readOnly(name) }
        }
    }

    private static let copyChunk = 1 << 20

    private static func copy(from source: FileHandle, to destination: FileHandle) throws {
        try source.seek(toOffset: 0)
        try destination.seek(toOffset: 0)
        var length: UInt64 = 0
        while let chunk = try source.read(upToCount: copyChunk), !chunk.isEmpty {
            try destination.write(contentsOf: chunk)
            length += UInt64(chunk.count)
        }
        try destination.truncate(atOffset: length)
        try destination.synchronize()
    }

    /// Rewrites the file itself, for when renaming a new one into place would
    /// detach hard links or lose metadata. Keeps the old bytes in a scratch file
    /// and tries to put them back on failure. Afterwards it reads back what it
    /// wrote: once the write has begun, anything that cannot be confirmed is
    /// reported as lost, so the caller keeps the text.
    private static func overwrite(_ existing: Existing, beside target: URL, with data: Data,
                                  duringWrite: () -> Void) throws -> FileStamp {
        let name = existing.name
        let descriptor = openat(existing.directory, name, O_RDWR | O_NOFOLLOW)
        guard descriptor >= 0 else {
            switch errno {
            case EACCES, EPERM, EROFS: throw SaveError.readOnly(name)
            case ENOENT, ELOOP: throw SaveError.changed(name)
            default: throw systemError()
            }
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        guard try stamp(of: handle) == existing.expected else { throw SaveError.changed(name) }
        return try withScratch(for: target) { scratch in
            let backupURL = scratch.appendingPathComponent("original")
            guard FileManager.default.createFile(atPath: backupURL.path, contents: nil) else { throw systemError() }
            let backup = try FileHandle(forUpdating: backupURL)
            defer { try? backup.close() }
            try copy(from: handle, to: backup)
            // Nothing changed while the old bytes were being set aside.
            try existing.requireUntouched()
            do {
                try handle.seek(toOffset: 0)
                try handle.write(contentsOf: data)
                try handle.truncate(atOffset: UInt64(data.count))
                try handle.synchronize()
            } catch {
                do { try copy(from: backup, to: handle) } catch {
                    throw SaveError.damaged(name, underlying: error)
                }
                throw error
            }
            duringWrite()
            do {
                let written = try stamp(of: handle)
                var named = stat()
                guard written.links > 0,
                      fstatat(existing.directory, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
                      FileStamp(named).identity == written.identity,
                      written.size == Int64(data.count) else { throw SaveError.lost(name) }
                try handle.seek(toOffset: 0)
                guard try digest(of: handle) == DiskVersion(stamp: written, data: data).digest,
                      try stamp(of: handle) == written else { throw SaveError.lost(name) }
                return written
            } catch {
                throw SaveError.lost(name)
            }
        }
    }

    private static func stamp(of handle: FileHandle) throws -> FileStamp {
        var info = stat()
        guard fstat(handle.fileDescriptor, &info) == 0 else { throw systemError() }
        return FileStamp(info)
    }

    static func copyMetadata(from: URL, to: URL) -> Bool {
        copyfile(from.path, to.path, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0
    }

    /// Creates the file inside the folder as opened by the caller, not by path,
    /// so a folder swapped in afterwards cannot receive it.
    private static func create(_ name: String, in directory: Int32, beside target: URL,
                               with data: Data) throws -> FileStamp {
        var existing = stat()
        guard fstatat(directory, name, &existing, AT_SYMLINK_NOFOLLOW) != 0 else { throw SaveError.changed(name) }
        guard errno == ENOENT else { throw systemError() }
        return try withScratch(for: target) { scratch in
            let replacement = scratch.appendingPathComponent(name)
            try data.write(to: replacement)
            guard let written = try FileStamp.of(replacement) else { throw POSIXError(.ENOENT) }
            // Fails rather than replace a file that appeared a moment ago.
            if renameatx_np(AT_FDCWD, replacement.path, directory, name, UInt32(RENAME_EXCL)) == 0 { return written }
            guard errno == ENOTSUP else { throw errno == EEXIST ? SaveError.changed(name) : systemError() }
            guard fstatat(directory, name, &existing, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT else {
                throw SaveError.changed(name)
            }
            guard renameat(AT_FDCWD, replacement.path, directory, name) == 0 else { throw systemError() }
            return written
        }
    }

    private static func withScratch<T>(for target: URL, _ body: (URL) throws -> T) throws -> T {
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: scratch) }
        return try body(scratch)
    }
}
