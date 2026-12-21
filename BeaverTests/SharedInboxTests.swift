import BeaverCore
import Foundation
import Testing

@testable import Beaver

struct SharedInboxTests {
    @Test func enqueueCopiesAcceptedFilesAndIgnoresOthers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "SharedInboxTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inbox = SharedInbox(directory: root.appendingPathComponent("Inbox", isDirectory: true))
        let pdf = root.appendingPathComponent("lease.pdf")
        let text = root.appendingPathComponent("notes.txt")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        try "notes".write(to: text, atomically: true, encoding: .utf8)

        let copies = try inbox.enqueue([pdf, text])
        #expect(copies.count == 1)
        #expect(copies[0].lastPathComponent == "lease.pdf")
        #expect(inbox.pendingFiles().map(\.lastPathComponent) == ["lease.pdf"])
        #expect(FileManager.default.fileExists(atPath: pdf.path))
    }

    @Test func shareAcceptanceKeepsPDFsAndImages() {
        #expect(ShareAcceptance.accepts(TestFixtures.samplePDF))
        #expect(ShareAcceptance.accepts(TestFixtures.samplePNG))
        #expect(!ShareAcceptance.accepts(URL(fileURLWithPath: "/tmp/notes.txt")))
    }

    @Test func importerCopiesInboxFilesIntoImportedStorage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "SharedInboxImporter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inbox = SharedInbox(directory: root.appendingPathComponent("Inbox", isDirectory: true))
        let imported = root.appendingPathComponent("Imported", isDirectory: true)
        let pdf = root.appendingPathComponent("lease.pdf")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        _ = try inbox.enqueue([pdf])

        let taken = try SharedInboxImporter.takePending(from: inbox, into: imported)
        #expect(taken.copies.count == 1)
        #expect(FileManager.default.fileExists(atPath: taken.copies[0].path))
        inbox.remove(taken.originals)
        #expect(inbox.pendingFiles().isEmpty)
    }
}

@MainActor
struct SharedInboxReactorTests {
    @Test func importSharedInboxAddsPendingFiles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "SharedInboxReactor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let inbox = SharedInbox(directory: root.appendingPathComponent("Inbox", isDirectory: true))
        let pdf = root.appendingPathComponent("lease.pdf")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        _ = try inbox.enqueue([pdf])

        let reactor = BeaverReactor(
            saveLocationProvider: MockSaveLocationProvider(),
            imageService: MockImageService(),
            exportService: MockExportService(),
            sharedInbox: inbox
        )
        await reactor.action(.importSharedInbox)

        #expect(reactor.state.pdfs.count == 1)
        #expect(inbox.pendingFiles().isEmpty)
    }
}
