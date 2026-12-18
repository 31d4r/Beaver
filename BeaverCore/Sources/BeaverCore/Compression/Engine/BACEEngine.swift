import CoreGraphics
import Foundation
import PDFKit

/// Beaver Adaptive Compression Engine. Local, content-aware encoding for PNG, JPEG, and raster PDFs.
public struct BACEEngine: Sendable {
    public init() {}

    public func compressImage(
        _ image: CGImage,
        format: PageExportFormat,
        mode: CompressionMode = .adaptive,
        dpi: CGFloat? = nil
    ) async throws -> (Data, CompressionResult) {
        try Task.checkCancellation()
        let classification = ContentClassifier.classify(image)
        return try await RateDistortionOptimizer.compressImage(
            image, format: format, mode: mode, dpi: dpi, classification: classification, referenceText: nil)
    }

    public func compressScanPages(
        _ pages: [CGImage],
        text: [RecognizedText?],
        mode: CompressionMode = .adaptive
    ) async throws -> (Data, CompressionResult) {
        try Task.checkCancellation()
        guard !pages.isEmpty else { throw CompressionError.invalidInput }
        var combined = Data()
        var original = 0
        var compressed = 0
        var usedMRC = false
        var usedFallback = false
        var candidates = 0
        var lastReport: QualityReport?
        let started = ContinuousClock.now

        let data = NSMutableData()
        guard
            let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw CompressionError.encodingFailed }

        for (index, page) in pages.enumerated() {
            try Task.checkCancellation()
            let pageText = text.indices.contains(index) ? text[index] : nil
            let classification = ContentClassifier.classify(page, text: pageText)
            let size = ScanPDFWriter.pageSize(for: page)
            let (pageData, result, mrc) = try await RateDistortionOptimizer.compressRasterPDFPage(
                page, pageSize: size, mode: mode, text: pageText, classification: classification)
            original += result.originalBytes
            compressed += result.compressedBytes
            usedMRC = usedMRC || mrc
            usedFallback = usedFallback || result.usedFallback
            candidates += result.candidateCount
            lastReport = result.qualityReport ?? lastReport
            guard let document = CGPDFDocument(CGDataProvider(data: pageData as CFData)!),
                let pdfPage = document.page(at: 1)
            else { throw CompressionError.encodingFailed }
            var box = pdfPage.getBoxRect(.mediaBox)
            context.beginPage(mediaBox: &box)
            context.drawPDFPage(pdfPage)
            context.endPage()
            combined = data as Data
        }
        context.closePDF()
        let duration = ContinuousClock.now - started
        _ = combined
        return (
            data as Data,
            CompressionResult(
                originalBytes: original,
                compressedBytes: (data as Data).count,
                qualityReport: lastReport,
                processingDuration: duration,
                usedMRC: usedMRC,
                usedFallback: usedFallback,
                candidateCount: candidates,
                selectedCodec: usedMRC ? "mrc-pdf" : "jpeg-pdf"
            )
        )
    }

    /// Redraws every page of `url` and compresses it. Each new page keeps that page's crop box
    /// after its saved rotation, because the bitmap is the page as shown. A locked or empty PDF
    /// is `CompressionError.invalidInput`. The source file is not changed.
    public func compressPDF(
        at url: URL,
        mode: CompressionMode = .adaptive
    ) async throws -> (Data, CompressionResult) {
        try Task.checkCancellation()
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
            throw CompressionError.invalidInput
        }

        var original = 0
        var usedMRC = false
        var usedFallback = false
        var candidates = 0
        var lastReport: QualityReport?
        let started = ContinuousClock.now

        let data = NSMutableData()
        guard
            let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw CompressionError.encodingFailed }

        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw CompressionError.encodingFailed }
            let box = page.bounds(for: .cropBox)
            let pageSize = RotationAngle(normalizing: page.rotation).rotatedSize(box.size)
            guard pageSize.width > 0, pageSize.height > 0 else { throw CompressionError.invalidInput }
            guard let image = PDFPageExporter.render(page) else { throw CompressionError.encodingFailed }
            let classification = ContentClassifier.classify(image)
            let (pageData, result, mrc) = try await RateDistortionOptimizer.compressRasterPDFPage(
                image, pageSize: pageSize, mode: mode, text: nil, classification: classification)
            original += result.originalBytes
            usedMRC = usedMRC || mrc
            usedFallback = usedFallback || result.usedFallback
            candidates += result.candidateCount
            lastReport = result.qualityReport ?? lastReport
            guard let compressedPage = CGPDFDocument(CGDataProvider(data: pageData as CFData)!),
                let pdfPage = compressedPage.page(at: 1)
            else { throw CompressionError.encodingFailed }
            var mediaBox = pdfPage.getBoxRect(.mediaBox)
            context.beginPage(mediaBox: &mediaBox)
            context.drawPDFPage(pdfPage)
            context.endPage()
        }
        context.closePDF()
        let duration = ContinuousClock.now - started
        return (
            data as Data,
            CompressionResult(
                originalBytes: original,
                compressedBytes: (data as Data).count,
                qualityReport: lastReport,
                processingDuration: duration,
                usedMRC: usedMRC,
                usedFallback: usedFallback,
                candidateCount: candidates,
                selectedCodec: usedMRC ? "mrc-pdf" : "jpeg-pdf"
            )
        )
    }
}
