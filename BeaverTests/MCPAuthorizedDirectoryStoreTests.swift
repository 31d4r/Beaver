#if os(macOS)
import Foundation
import Testing
@testable import Beaver

struct MCPAuthorizedDirectoryStoreTests {
    @Test func rejectsStaleAndMovedPersistentBookmarks() {
        let root = URL(fileURLWithPath: "/tmp/beaver-authorized", isDirectory: true)
        let record = MCPAuthorizedDirectoryStore.Record(
            id: "test", path: root.path, bookmark: Data(), state: .ready, identity: .init(device: 1, inode: 1))
        #expect(MCPAuthorizedDirectoryStore.permitsResolution(record, url: root, stale: false))
        #expect(!MCPAuthorizedDirectoryStore.permitsResolution(record, url: root, stale: true))
        #expect(
            !MCPAuthorizedDirectoryStore.permitsResolution(
                record, url: root.appendingPathComponent("../outside"), stale: false))
        #expect(
            !MCPAuthorizedDirectoryStore.permitsResolution(
                record, url: URL(string: "https://example.com")!, stale: false))
    }

    @Test func detectsDirectoryReplacement() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let original = parent.appendingPathComponent("original", isDirectory: true)
        let moved = parent.appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
        let identity = try #require(MCPAuthorizedDirectoryStore.directoryIdentity(original))
        try FileManager.default.moveItem(at: original, to: moved)
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
        #expect(MCPAuthorizedDirectoryStore.directoryIdentity(original) != identity)
        #expect(MCPAuthorizedDirectoryStore.directoryIdentity(moved) == identity)
    }

    @Test func refusesSymbolicLinkAsDirectoryRoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target", isDirectory: true)
        let link = root.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(MCPAuthorizedDirectoryStore.canOpenDirectory(target))
        #expect(!MCPAuthorizedDirectoryStore.canOpenDirectory(link))
        #expect(!MCPAuthorizedDirectoryStore.canOpenDirectory(root.appendingPathComponent("missing")))
    }
}
#endif
