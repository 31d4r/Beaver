import BeaverCore
import Foundation
import ImageIO
import PDFKit
import Testing

struct BeaverCoreInjectedReaderTests {
    @Test func pdfCompositionAndExtractionUseInjectedBytes() throws {
        let bytes = try Data(contentsOf: TestFixtures.samplePDF)
        let missingURL = URL(fileURLWithPath: "/beaver-test-does-not-exist.pdf")
        let loader: @Sendable (URL) -> PDFDocument? = { _ in PDFDocument(data: bytes) }
        let pdfService = PDFService(documentLoader: loader)
        let merged = pdfService.mergePDFs(urls: [missingURL], rotations: [.none])
        #expect(merged.document?.pageCount == 2)
        #expect(merged.skippedURLs.isEmpty)
        let exporter = PDFPageExporter(documentLoader: loader)
        let extracted = try exporter.extractPDF(PageExportSource(url: missingURL, pages: [1, 0]))
        #expect(extracted.pageCount == 2)
    }

    @Test func imageConversionUsesInjectedBytes() throws {
        let bytes = try Data(contentsOf: TestFixtures.samplePNG)
        let missingURL = URL(fileURLWithPath: "/beaver-test-does-not-exist.png")
        let imageService = ImageService(sourceProvider: { _ in CGImageSourceCreateWithData(bytes as CFData, nil) })
        let result = imageService.convertImagesToPDF(imageUrls: [missingURL])
        #expect(result.document?.pageCount == 1)
        #expect(result.skippedURLs.isEmpty)
    }
}
