import BeaverCore
import Foundation
import PDFKit
import Testing

struct PDFOperationsTests {
    @Test func mergeWritesANewPDFAndLeavesOriginals() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("a.pdf")
        let second = directory.appendingPathComponent("b.pdf")
        try FileManager.default.copyItem(at: fixture("sample.pdf"), to: first)
        try FileManager.default.copyItem(at: fixture("sample.pdf"), to: second)
        let output = directory.appendingPathComponent("merged.pdf")

        try PDFOperations().merge(urls: [first, second], to: output)

        let merged = try #require(PDFDocument(url: output))
        let original = try #require(PDFDocument(url: first))
        #expect(merged.pageCount == original.pageCount * 2)
        #expect(FileManager.default.fileExists(atPath: first.path))
    }

    @Test func splitWritesOneFilePerPage() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("sample.pdf")
        try FileManager.default.copyItem(at: fixture("sample.pdf"), to: source)
        let pages = try #require(PDFDocument(url: source)).pageCount

        let outputs = try PDFOperations().split(
            url: source, into: directory.appendingPathComponent("split", isDirectory: true))

        #expect(outputs.count == pages)
    }

    @Test func extractUsesOneBasedPages() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("sample.pdf")
        try FileManager.default.copyItem(at: fixture("sample.pdf"), to: source)
        let output = directory.appendingPathComponent("extracted.pdf")

        try PDFOperations().extract(url: source, pages: [1], to: output)

        #expect(PDFDocument(url: output)?.pageCount == 1)
    }

    @Test func extractRejectsPageZero() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("sample.pdf")
        try FileManager.default.copyItem(at: fixture("sample.pdf"), to: source)

        #expect(throws: PDFOperationError.invalidPages) {
            try PDFOperations().extract(
                url: source, pages: [0], to: directory.appendingPathComponent("bad.pdf"))
        }
    }

    @Test func compressReturnsPDFData() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("sample.pdf")
        try FileManager.default.copyItem(at: fixture("sample.pdf"), to: source)

        let data = try await PDFOperations().compress(url: source, mode: .lossless)
        #expect(PDFDocument(data: data)?.pageCount ?? 0 > 0)
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PDFOperationsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
    }
}
