import CoreGraphics
import Foundation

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
}
