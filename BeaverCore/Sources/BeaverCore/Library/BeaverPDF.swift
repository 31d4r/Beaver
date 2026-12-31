import CoreGraphics
import Foundation
import PDFKit

/// Public entry point for apps that embed Beaver PDF operations.
/// Camera capture stays in the Beaver app. Scanning here starts from an existing image.
public enum BeaverPDF: Sendable {
    public static func merge(urls: [URL], to destination: URL) throws {
        try PDFOperations().merge(urls: urls, to: destination)
    }

    public static func split(url: URL, into directory: URL) throws -> [URL] {
        try PDFOperations().split(url: url, into: directory)
    }

    /// `pages` are 1-based.
    public static func extract(url: URL, pages: [Int], to destination: URL) throws {
        try PDFOperations().extract(url: url, pages: pages, to: destination)
    }

    public static func compress(
        url: URL,
        mode: CompressionMode = .adaptive,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Data {
        try await PDFOperations().compress(url: url, mode: mode, progress: progress)
    }

    public static func imagesToPDF(
        urls: [URL],
        compression: CompressionMode = .adaptive,
        to destination: URL
    ) async throws {
        try await PDFOperations().imagesToPDF(urls: urls, compression: compression, to: destination)
    }

    /// `pages` are 1-based. `nil` exports every page.
    public static func pdfToImages(
        url: URL,
        pages: [Int]? = nil,
        format: PageExportFormat,
        compression: CompressionMode = .adaptive,
        into directory: URL
    ) async throws -> [URL] {
        try await PDFOperations().pdfToImages(
            url: url, pages: pages, format: format, compression: compression, into: directory)
    }

    /// Finds a page in a photo. Returns `nil` when no page stands out.
    public static func detectPage(in image: CGImage) async -> DocumentQuad? {
        await DocumentDetector.detect(in: image)
    }

    /// Flattens `image` using `quad` and writes a one-page PDF.
    public static func scanImageToPDF(
        _ image: CGImage,
        quad: DocumentQuad,
        compression: CompressionMode = .adaptive,
        to destination: URL
    ) async throws {
        guard
            let flattened = ScanImageProcessor().process(image, quad: quad, filter: .original)
        else {
            throw PDFOperationError.unreadable
        }
        let (data, _) = try await BACEEngine().compressScanPages(
            [flattened], text: [nil], mode: compression)
        try FileIOService().write(data: data, to: destination)
    }
}
