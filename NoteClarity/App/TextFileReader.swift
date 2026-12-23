import Foundation
import Darwin

/// A single bounded read contract for open, reload and session restoration.
/// O_NONBLOCK also prevents an accidentally opened FIFO from hanging the app.
enum TextFileReader {
    /// Variable only so tests can lower it.
    static var sizeLimit = 50_000_000

    /// The bytes together with exactly which file they came from.
    struct Snapshot {
        let data: Data
        let file: URL
        let disk: DiskVersion
    }

    static func read(_ url: URL, limit: Int = sizeLimit) throws -> Data {
        try snapshot(url, limit: limit).data
    }

    static func snapshot(_ url: URL, limit: Int = sizeLimit) throws -> Snapshot {
        precondition(limit >= 0 && limit < Int.max)
        let file = try FileSaver.target(of: url)
        // Already resolved, so a link here means it was swapped just now.
        let fd = file.path.withCString { Darwin.open($0, O_RDONLY | O_NONBLOCK | O_NOFOLLOW) }
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard info.st_mode & S_IFMT == S_IFREG else {
            throw NSError(domain: "NoteClarity.File", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Only regular text files can be opened."])
        }
        guard info.st_size <= limit else { throw tooLarge(limit) }
        var result = Data()
        while let chunk = try handle.read(upToCount: min(65_536, limit - result.count + 1)), !chunk.isEmpty {
            guard chunk.count <= limit - result.count else { throw tooLarge(limit) }
            result.append(chunk)
        }
        // `info` predates the read, so a write during it shows up as a change later.
        return Snapshot(data: result, file: file, disk: DiskVersion(stamp: FileStamp(info), data: result))
    }

    private static func tooLarge(_ limit: Int) -> Error {
        NSError(domain: "NoteClarity.File", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "File exceeds the editor limit of \(limit) bytes."])
    }
}
