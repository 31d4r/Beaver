#if os(macOS)
import Darwin
import Foundation
import Security

/// Shared metadata and bookmark handoff. Persistent bookmarks belong to the agent.
struct MCPAuthorizedDirectoryStore: Sendable {
    enum StoreError: Error {
        case keychain(OSStatus)
        case invalidDirectory, corruptRecord
    }
    enum State: String, Codable, Sendable { case pending, ready, needsAuthorization }
    struct DirectoryIdentity: Codable, Equatable, Sendable {
        let device: UInt64
        let inode: UInt64
    }
    struct Record: Codable, Identifiable, Sendable {
        let id: String
        let path: String
        var bookmark: Data
        var state: State
        let identity: DirectoryIdentity?
    }

    private let accessGroup: String
    private let service = "com.eldartutnjic.PDFHub.mcp.directories"

    static func shared() throws -> Self {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "MCPKeychainAccessGroup") as? String,
            !group.isEmpty, !group.contains("$(")
        else { throw StoreError.corruptRecord }
        return Self(accessGroup: group)
    }

    private var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    func list() throws -> [Record] {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
        guard let values = result as? [Data] else { throw StoreError.corruptRecord }
        return try values.map { try JSONDecoder().decode(Record.self, from: $0) }.sorted { $0.path < $1.path }
    }

    /// The URL must come directly from the user's directory selection panel.
    func addSelectedDirectory(_ url: URL) throws {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw StoreError.invalidDirectory
        }
        guard let identity = Self.directoryIdentity(url) else { throw StoreError.invalidDirectory }
        let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let record = Record(
            id: UUID().uuidString, path: url.standardizedFileURL.path, bookmark: bookmark, state: .pending,
            identity: identity)
        var query = base
        query[kSecAttrAccount as String] = record.id
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecValueData as String] = try JSONEncoder().encode(record)
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
    }

    func remove(_ id: String) throws {
        var query = base
        query[kSecAttrAccount as String] = id
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StoreError.keychain(status) }
    }

    /// Updates only an existing item. A concurrently removed grant cannot be recreated.
    private func update(_ record: Record) throws -> Bool {
        var query = base
        query[kSecAttrAccount as String] = record.id
        let status = SecItemUpdate(
            query as CFDictionary, [kSecValueData as String: try JSONEncoder().encode(record)] as CFDictionary)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
        return true
    }

    static func permitsResolution(_ record: Record, url: URL, stale: Bool) -> Bool {
        url.isFileURL && url.standardizedFileURL.path == record.path
            && (record.state == .pending || !stale)
    }

    static func directoryIdentity(_ url: URL) -> DirectoryIdentity? {
        let descriptor = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { return nil }
        return DirectoryIdentity(device: UInt64(bitPattern: Int64(info.st_dev)), inode: UInt64(info.st_ino))
    }

    static func canOpenDirectory(_ url: URL) -> Bool { directoryIdentity(url) != nil }

    /// Call only from the agent, whose identity owns the resulting scoped bookmark.
    func validateForAgent(includeReady: Bool = true) throws -> [Record] {
        var checked: [Record] = []
        for var record in try list() {
            if record.state == .ready && !includeReady {
                checked.append(record)
                continue
            }
            do {
                var stale = false
                let options: URL.BookmarkResolutionOptions =
                    record.state == .pending
                    ? [.withoutUI, .withoutMounting] : [.withSecurityScope, .withoutUI, .withoutMounting]
                guard record.state != .needsAuthorization else {
                    checked.append(record)
                    continue
                }
                let url = try URL(
                    resolvingBookmarkData: record.bookmark, options: options, relativeTo: nil,
                    bookmarkDataIsStale: &stale)
                guard Self.permitsResolution(record, url: url, stale: stale) else {
                    throw StoreError.invalidDirectory
                }
                guard url.startAccessingSecurityScopedResource() else { throw StoreError.invalidDirectory }
                defer { url.stopAccessingSecurityScopedResource() }
                guard let expected = record.identity,
                    Self.directoryIdentity(url) == expected
                else { throw StoreError.invalidDirectory }
                if record.state == .pending {
                    record.bookmark = try url.bookmarkData(
                        options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
                    record.state = .ready
                    guard try update(record) else { continue }
                }
            } catch StoreError.keychain(let status) {
                throw StoreError.keychain(status)
            } catch {
                record.state = .needsAuthorization
                guard try update(record) else { continue }
            }
            checked.append(record)
        }
        return checked
    }
}
#endif
