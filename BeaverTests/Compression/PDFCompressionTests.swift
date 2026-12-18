import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import BeaverCore

struct PDFCompressionTests {
    @Test func compressPDFKeepsTheCropBoxAndStaysReadable() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PDFCompressionTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("page.pdf")
        let pageSize = CGSize(width: 90, height: 120)
        try Self.writePage(size: pageSize, to: source)

        let (data, _) = try await BACEEngine().compressPDF(at: source, mode: .lossless)

        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == 1)
        let page = try #require(document.page(at: 0))
        let box = page.bounds(for: .mediaBox)
        #expect(abs(box.width - pageSize.width) < 0.5)
        #expect(abs(box.height - pageSize.height) < 0.5)
        #expect(try Data(contentsOf: source).count > 0)
    }

    @Test func compressPDFRejectsAFileThatCannotBeOpened() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PDFCompressionTests-missing-\(UUID().uuidString).pdf")

        await #expect(throws: CompressionError.invalidInput) {
            _ = try await BACEEngine().compressPDF(at: missing, mode: .lossless)
        }
    }

    private static func writePage(size: CGSize, to url: URL) throws {
        var box = CGRect(origin: .zero, size: size)
        guard
            let consumer = CGDataConsumer(url: url as CFURL),
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { throw CompressionError.encodingFailed }
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 8, y: 8, width: 24, height: 24))
        context.endPDFPage()
        context.closePDF()
    }
}
