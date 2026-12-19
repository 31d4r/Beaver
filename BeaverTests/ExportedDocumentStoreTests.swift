#if os(iOS)
import Foundation
import Testing
@testable import Beaver

@MainActor
struct ExportedDocumentStoreTests {
    private let documents: URL
    private let store: ExportedDocumentStore

    init() throws {
        documents = FileManager.default.temporaryDirectory
            .appendingPathComponent("BeaverExportedDocumentStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        store = ExportedDocumentStore(directory: documents)
    }

    @discardableResult
    private func writeFile(_ name: String, in folder: URL, modifiedAt date: Date) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data("sample".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    @Test func loadDocumentsIncludesScansAndExportFoldersSortedNewestFirst() throws {
        let olderDate = Date(timeIntervalSince1970: 1_700_000_000)
        let scanDate = Date(timeIntervalSince1970: 1_700_000_500)
        let newerDate = Date(timeIntervalSince1970: 1_700_001_000)

        let olderFolder = documents.appendingPathComponent("export-2026-11-13_10-00-00", isDirectory: true)
        let newerFolder = documents.appendingPathComponent("export-2026-11-13_11-00-00", isDirectory: true)
        let unrelatedFolder = documents.appendingPathComponent("other-folder", isDirectory: true)

        try writeFile("Older.pdf", in: olderFolder, modifiedAt: olderDate)
        try writeFile("Newer.png", in: newerFolder, modifiedAt: newerDate)
        try writeFile("Scan.pdf", in: documents, modifiedAt: scanDate)
        try writeFile("Notes.txt", in: documents, modifiedAt: newerDate)
        try writeFile("Ignored.pdf", in: unrelatedFolder, modifiedAt: newerDate)

        let loaded = store.loadDocuments()

        #expect(loaded.map(\.name) == ["Newer.png", "Scan.pdf", "Older.pdf"])
        #expect(loaded[0].isPDF == false)
        #expect(loaded[1].isPDF == true)
        #expect(loaded[2].isPDF == true)
    }

    @Test func deleteRemovesFileAndPrunesEmptyExportFolder() throws {
        let folder = documents.appendingPathComponent("export-2026-11-13_12-00-00", isDirectory: true)
        let fileURL = try writeFile("Merged.pdf", in: folder, modifiedAt: Date())

        let loaded = store.loadDocuments()
        let doc = try #require(loaded.first)

        try store.delete(doc)

        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(store.loadDocuments().isEmpty)
    }

    @Test func deleteRemovesTwoFilesAndPrunesEmptyExportFolder() throws {
        let folder = documents.appendingPathComponent("export-2026-11-13_12-02-00", isDirectory: true)
        let first = try writeFile("Page1.png", in: folder, modifiedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let second = try writeFile("Page2.png", in: folder, modifiedAt: Date(timeIntervalSince1970: 1_700_000_100))

        let loaded = store.loadDocuments()
        let page1 = try #require(loaded.first { $0.name == "Page1.png" })
        let page2 = try #require(loaded.first { $0.name == "Page2.png" })

        try store.delete(page1)
        try store.delete(page2)

        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(!FileManager.default.fileExists(atPath: second.path))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(store.loadDocuments().isEmpty)
    }

    @Test func deleteKeepsExportFolderWhenOtherFilesRemain() throws {
        let folder = documents.appendingPathComponent("export-2026-11-13_12-05-00", isDirectory: true)
        let first = try writeFile("Page1.png", in: folder, modifiedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let second = try writeFile("Page2.png", in: folder, modifiedAt: Date(timeIntervalSince1970: 1_700_000_100))

        let loaded = store.loadDocuments()
        let page2 = try #require(loaded.first { $0.name == "Page2.png" })

        try store.delete(page2)

        #expect(!FileManager.default.fileExists(atPath: second.path))
        #expect(FileManager.default.fileExists(atPath: first.path))
        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(store.loadDocuments().map(\.name) == ["Page1.png"])
    }

    @Test func deleteRemovesAScanSavedInDocuments() throws {
        let fileURL = try writeFile("Scan.pdf", in: documents, modifiedAt: Date())
        let doc = try #require(store.loadDocuments().first)

        try store.delete(doc)

        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        #expect(FileManager.default.fileExists(atPath: documents.path))
        #expect(store.loadDocuments().isEmpty)
    }

    @Test func renamePreservesExtensionAndMovesFileOnDisk() throws {
        let folder = documents.appendingPathComponent("export-2026-11-13_12-10-00", isDirectory: true)
        let original = try writeFile("Merged.pdf", in: folder, modifiedAt: Date())

        let doc = try #require(store.loadDocuments().first)
        let renamed = try store.rename(doc, to: "Invoice 2026")

        #expect(renamed.name == "Invoice 2026.pdf")
        #expect(!FileManager.default.fileExists(atPath: original.path))
        #expect(FileManager.default.fileExists(atPath: renamed.url.path))
        #expect(store.loadDocuments().map(\.name) == ["Invoice 2026.pdf"])
    }
}
#endif
