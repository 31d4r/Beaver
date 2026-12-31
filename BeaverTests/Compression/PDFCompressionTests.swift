import CoreGraphics
import CoreText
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

    @Test func compressDigitalPDFKeepsExtractableText() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PDFCompressionTests-digital-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("digital.pdf")
        try Self.writeDigitalPage(to: source)

        let progress = ProgressLog()
        let (data, result) = try await BACEEngine().compressPDF(at: source, mode: .adaptive) { fraction in
            progress.append(fraction)
        }

        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == 1)
        let text = document.page(at: 0)?.string ?? ""
        #expect(text.contains("Searchable digital page"))
        #expect(result.selectedCodec == "pdf-objects")
        #expect(progress.last == 1)
        let originalBytes = try Data(contentsOf: source).count
        #expect(data.count <= originalBytes)
    }

    @Test func compressImagePDFShrinksAdaptiveAndMaximumAndKeepsText() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PDFCompressionTests-image-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("image.pdf")
        try Self.writeImageTextPage(to: source)
        let originalBytes = try Data(contentsOf: source).count

        let lossless = try await BACEEngine().compressPDF(at: source, mode: .lossless)
        let adaptive = try await BACEEngine().compressPDF(at: source, mode: .adaptive)
        let maximum = try await BACEEngine().compressPDF(at: source, mode: .maximum)

        #expect(lossless.0.count <= originalBytes)
        #expect(adaptive.0.count < originalBytes)
        #expect(maximum.0.count < originalBytes)
        #expect(maximum.0.count <= adaptive.0.count)
        #expect(adaptive.0.count != lossless.0.count || maximum.0.count != lossless.0.count)

        for data in [lossless.0, adaptive.0, maximum.0] {
            let document = try #require(PDFDocument(data: data))
            #expect(document.pageCount == 1)
            let text = document.page(at: 0)?.string ?? ""
            #expect(text.contains("Searchable digital page"))
        }
    }

    @Test func compressScannedPDFStaysReadable() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "PDFCompressionTests-scanned-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("scanned.pdf")
        try Self.writePage(size: CGSize(width: 120, height: 160), to: source)

        let (data, result) = try await BACEEngine().compressPDF(at: source, mode: .adaptive)
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == 1)
        #expect(result.selectedCodec == "jpeg-pdf" || result.selectedCodec == "mrc-pdf")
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

    private final class ProgressLog: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []

        func append(_ value: Double) {
            lock.lock()
            values.append(value)
            lock.unlock()
        }

        var last: Double? {
            lock.lock()
            defer { lock.unlock() }
            return values.last
        }
    }

    private static func writeDigitalPage(to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 300, height: 400)
        guard
            let consumer = CGDataConsumer(url: url as CFURL),
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { throw CompressionError.encodingFailed }
        context.beginPDFPage(nil)
        let text =
            "Searchable digital page with enough characters to classify as a digital PDF page for compression."
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: CTFontCreateWithName("Helvetica" as CFString, 12, nil),
                .foregroundColor: CGColor(gray: 0, alpha: 1),
            ])
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: 24, y: 360)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
    }

    private static func writeImageTextPage(to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard
            let consumer = CGDataConsumer(url: url as CFURL),
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { throw CompressionError.encodingFailed }
        context.beginPDFPage(nil)
        context.draw(
            Self.photoImage(width: 1200, height: 1600), in: CGRect(x: 36, y: 80, width: 540, height: 680))
        let text =
            "Searchable digital page with enough characters to classify as a digital PDF page for compression."
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: CTFontCreateWithName("Helvetica" as CFString, 12, nil),
                .foregroundColor: CGColor(gray: 0, alpha: 1),
            ])
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: 36, y: 760)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
    }

    private static func photoImage(width: Int, height: Int) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let colors =
            [
                CGColor(red: 0.12, green: 0.22, blue: 0.55, alpha: 1),
                CGColor(red: 0.85, green: 0.45, blue: 0.20, alpha: 1),
                CGColor(red: 0.95, green: 0.90, blue: 0.70, alpha: 1),
            ] as CFArray
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.55, 1])!
        context.drawLinearGradient(
            gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 0.35))
        context.fillEllipse(in: CGRect(x: width / 5, y: height / 4, width: width / 2, height: height / 3))
        return context.makeImage()!
    }
}
