#if os(macOS)
import Darwin
import Foundation

/// Descriptor-relative access to files below a user-authorized directory.
enum MCPFileAccess {
    enum AccessError: Error, Equatable {
        case invalidPath, denied, notFound, notRegularFile, tooLarge, exists, unsupportedVolume, io(Int32), changed
    }
    static let maxFileBytes = 100 * 1024 * 1024
    static let maxEntries = 1_000

    struct Entry: Equatable {
        let name: String
        let type: String
        let size: Int64
    }

    static func components(_ path: String, allowRoot: Bool = false) throws -> [String] {
        if allowRoot && (path.isEmpty || path == ".") { return [] }
        guard !path.isEmpty, !path.hasPrefix("/"), !path.utf8.contains(0), path.utf8.count <= 4096 else {
            throw AccessError.invalidPath
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        // A single child can be opened atomically relative to the authorized root.
        // Nested directory descriptors can be moved outside that root concurrently.
        guard parts.count == 1, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 })
        else {
            throw AccessError.invalidPath
        }
        return parts
    }

    private static func mapError(_ code: Int32) -> AccessError {
        switch code {
        case ENOENT: .notFound
        case EEXIST: .exists
        case ELOOP, ENOTDIR, EACCES, EPERM: .denied
        default: .io(code)
        }
    }

    /// Resolve a direct child in one kernel operation without following a symbolic link.
    private static func directory(root: Int32, path: String) throws -> Int32 {
        let fd: Int32 =
            path.isEmpty ? dup(root) : openat(root, path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw mapError(errno) }
        return fd
    }

    static func read(root: Int32, path: String, check: () throws -> Void = { try Task.checkCancellation() }) throws
        -> Data
    {
        try check()
        _ = try components(path)
        let fd = openat(root, path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw mapError(errno) }
        defer { close(fd) }
        var before = stat()
        guard fstat(fd, &before) == 0 else { throw mapError(errno) }
        guard before.st_mode & S_IFMT == S_IFREG, before.st_nlink == 1 else { throw AccessError.notRegularFile }
        guard before.st_size >= 0, before.st_size <= maxFileBytes else { throw AccessError.tooLarge }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            try check()
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                throw mapError(errno)
            }
            if count == 0 { break }
            guard result.count + count <= maxFileBytes else { throw AccessError.tooLarge }
            result.append(contentsOf: buffer.prefix(count))
        }
        var after = stat()
        guard fstat(fd, &after) == 0 else { throw mapError(errno) }
        guard before.st_dev == after.st_dev, before.st_ino == after.st_ino,
            before.st_size == after.st_size, before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
            before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
            before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
            before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec,
            after.st_nlink == 1
        else { throw AccessError.changed }
        return result
    }

    static func writeNew(
        root: Int32, path: String, data: Data,
        check: () throws -> Void = { try Task.checkCancellation() },
        authorize: () throws -> Void = {}
    ) throws {
        try check()
        guard data.count <= maxFileBytes else { throw AccessError.tooLarge }
        _ = try components(path)
        try check()
        // Stage in the agent's sandboxed temporary directory. Unlink immediately so
        // no pathname can be substituted while writing or before publication.
        var temporaryPath = Array((NSTemporaryDirectory() + "beaver-mcp-XXXXXX").utf8CString)
        let fd = mkstemp(&temporaryPath)
        guard fd >= 0 else { throw mapError(errno) }
        defer { close(fd) }
        guard unlink(&temporaryPath) == 0 else { throw mapError(errno) }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                try check()
                let count = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0 {
                    if errno == EINTR { continue }
                    throw mapError(errno)
                }
                guard count > 0 else { throw AccessError.io(EIO) }
                offset += count
            }
        }
        try check()
        guard fsync(fd) == 0 else { throw mapError(errno) }
        // The source is an open descriptor and the destination is one direct child
        // of the authorized root. fclonefileat fails if the name already exists.
        try authorize()
        try check()
        guard fclonefileat(fd, root, path, 0) == 0 else {
            let code = errno
            if code == EXDEV || code == ENOTSUP { throw AccessError.unsupportedVolume }
            throw mapError(code)
        }
    }

    static func list(root: Int32, path: String) throws -> (entries: [Entry], truncated: Bool) {
        let parts = try components(path, allowRoot: true)
        let fd = try directory(root: root, path: parts.joined(separator: "/"))
        guard let stream = fdopendir(fd) else {
            let error = mapError(errno)
            close(fd)
            throw error
        }
        defer { closedir(stream) }
        var entries: [Entry] = []
        var truncated = false
        while true {
            errno = 0
            guard let item = readdir(stream) else {
                if errno != 0 { throw mapError(errno) }
                break
            }
            let name = withUnsafePointer(to: &item.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(validatingCString: $0) }
            }
            guard let name, name != ".", name != ".." else { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            let kind = info.st_mode & S_IFMT
            guard kind == S_IFREG || kind == S_IFDIR else { continue }
            if entries.count == maxEntries {
                truncated = true
                break
            }
            entries.append(Entry(name: name, type: kind == S_IFDIR ? "directory" : "file", size: info.st_size))
        }
        return (entries.sorted { $0.name < $1.name }, truncated)
    }

    static func withAuthorizedRoot<T>(_ id: String, _ operation: (Int32) throws -> T) throws -> T {
        let store = try MCPAuthorizedDirectoryStore.shared()
        guard let record = try store.list().first(where: { $0.id == id }), record.state == .ready,
            let expected = record.identity
        else { throw AccessError.denied }
        var stale = false
        let url = try URL(
            resolvingBookmarkData: record.bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
            relativeTo: nil, bookmarkDataIsStale: &stale)
        guard MCPAuthorizedDirectoryStore.permitsResolution(record, url: url, stale: stale),
            url.startAccessingSecurityScopedResource()
        else { throw AccessError.denied }
        defer { url.stopAccessingSecurityScopedResource() }
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw mapError(errno) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0,
            UInt64(bitPattern: Int64(info.st_dev)) == expected.device,
            UInt64(info.st_ino) == expected.inode,
            try store.list().contains(where: { $0.id == id && $0.state == .ready && $0.identity == expected })
        else {
            throw AccessError.denied
        }
        return try operation(fd)
    }
}
#endif
