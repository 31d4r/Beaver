#if os(macOS)
import Darwin
import Foundation
import Testing
@testable import Beaver

struct MCPFileAccessTests {
    private func fixture(_ action: (URL, Int32) throws -> Void) throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        let root = parent.appendingPathComponent("authorized", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        defer { close(fd) }
        try action(parent, fd)
    }

    @Test func rejectsTraversalAndSymbolicLinks() throws {
        try fixture { parent, root in
            let outside = parent.appendingPathComponent("secret")
            try Data("secret".utf8).write(to: outside)
            let link = parent.appendingPathComponent("authorized/link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
            for path in [
                "../secret", "/etc/passwd", "nested/../../secret", "a//b", "nested/file.pdf", "./secret", "link",
            ] {
                #expect(throws: (any Error).self) { try MCPFileAccess.read(root: root, path: path) }
            }
        }
    }

    @Test func exclusiveOutputNeverOverwritesAndSkipsLinks() throws {
        try fixture { parent, root in
            try MCPFileAccess.writeNew(root: root, path: "result.pdf", data: Data("first".utf8))
            #expect(throws: MCPFileAccess.AccessError.exists) {
                try MCPFileAccess.writeNew(root: root, path: "result.pdf", data: Data("second".utf8))
            }
            #expect(try MCPFileAccess.read(root: root, path: "result.pdf") == Data("first".utf8))
            try FileManager.default.createSymbolicLink(
                at: parent.appendingPathComponent("authorized/link"), withDestinationURL: parent)
            let entries = try MCPFileAccess.list(root: root, path: ".").entries
            #expect(entries.map(\.name) == ["result.pdf"])
        }
    }

    @Test func rootDescriptorRemainsBoundToAuthorizedDirectory() throws {
        try fixture { parent, root in
            let authorized = parent.appendingPathComponent("authorized")
            let moved = parent.appendingPathComponent("moved")
            let outside = parent.appendingPathComponent("outside")
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
            try FileManager.default.moveItem(at: authorized, to: moved)
            try FileManager.default.createSymbolicLink(at: authorized, withDestinationURL: outside)
            try MCPFileAccess.writeNew(root: root, path: "result.pdf", data: Data("result".utf8))
            #expect(FileManager.default.fileExists(atPath: moved.appendingPathComponent("result.pdf").path))
            #expect(!FileManager.default.fileExists(atPath: outside.appendingPathComponent("result.pdf").path))
        }
    }

    @Test func concurrentWritersNeverOverwrite() async throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let fd = open(parent.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        defer { close(fd) }
        let successes = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for index in 0..<12 {
                group.addTask {
                    (try? MCPFileAccess.writeNew(root: fd, path: "same.pdf", data: Data("\(index)".utf8))) != nil
                }
            }
            var count = 0
            for await success in group where success { count += 1 }
            return count
        }
        #expect(successes == 1)
    }

    @Test func cancellationStopsBeforeCreatingOutput() throws {
        try fixture { _, root in
            #expect(throws: CancellationError.self) {
                try MCPFileAccess.writeNew(
                    root: root, path: "cancelled.pdf", data: Data("result".utf8),
                    check: { throw CancellationError() })
            }
            #expect(throws: MCPFileAccess.AccessError.notFound) {
                try MCPFileAccess.read(root: root, path: "cancelled.pdf")
            }
        }
    }

    @Test func revocationBeforePublicationLeavesNoOutput() throws {
        try fixture { _, root in
            #expect(throws: MCPFileAccess.AccessError.denied) {
                try MCPFileAccess.writeNew(root: root, path: "revoked.pdf", data: Data("result".utf8)) {
                    guard faccessat(root, "revoked.pdf", F_OK, 0) != 0, errno == ENOENT else {
                        throw MCPFileAccess.AccessError.changed
                    }
                    throw MCPFileAccess.AccessError.denied
                }
            }
            #expect(throws: MCPFileAccess.AccessError.notFound) {
                try MCPFileAccess.read(root: root, path: "revoked.pdf")
            }
        }
    }

    @Test func cancellationDuringStagingLeavesNoOutput() throws {
        try fixture { _, root in
            var checks = 0
            #expect(throws: CancellationError.self) {
                try MCPFileAccess.writeNew(
                    root: root, path: "cancelled.pdf", data: Data(repeating: 1, count: 100_000),
                    check: {
                        checks += 1
                        if checks == 4 { throw CancellationError() }
                    })
            }
            #expect(throws: MCPFileAccess.AccessError.notFound) {
                try MCPFileAccess.read(root: root, path: "cancelled.pdf")
            }
        }
    }

    @Test func rejectsHardLinks() throws {
        try fixture { parent, root in
            let original = parent.appendingPathComponent("original")
            try Data("secret".utf8).write(to: original)
            try FileManager.default.linkItem(at: original, to: parent.appendingPathComponent("authorized/hardlink"))
            #expect(throws: MCPFileAccess.AccessError.notRegularFile) {
                try MCPFileAccess.read(root: root, path: "hardlink")
            }
        }
    }
}
#endif
