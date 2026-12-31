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

        for (index, page) in pages.enumerated() {
            try Task.checkCancellation()
            let pageText = text.indices.contains(index) ? text[index] : nil
            let classification = ContentClassifier.classify(page, text: pageText)
            let size = ScanPDFWriter.pageSize(for: page)
            let (pageData, result, mrc) = try await RateDistortionOptimizer.compressRasterPDFPage(
                page, pageSize: size, mode: mode, text: pageText, classification: classification)
            original += result.originalBytes
            usedMRC = usedMRC || mrc
            usedFallback = usedFallback || result.usedFallback
            candidates += result.candidateCount
            lastReport = result.qualityReport ?? lastReport
            try Self.drawPDFPage(pageData, into: context)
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

    /// Compresses `url` into a new PDF. Digital and hybrid pages are rewritten as PDF objects.
    /// Scanned pages stay on the BACE raster path. A locked, signed, encrypted, or empty PDF
    /// is `CompressionError.invalidInput`. The source file is not changed.
    public func compressPDF(
        at url: URL,
        mode: CompressionMode = .adaptive,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> (Data, CompressionResult) {
        try Task.checkCancellation()
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
            throw CompressionError.invalidInput
        }
        guard PDFSafety.allowsRewrite(document) else { throw CompressionError.invalidInput }

        let originalData = try Data(contentsOf: url)
        let started = ContinuousClock.now
        let pageCount = document.pageCount
        var kinds: [PDFPageKind] = []
        kinds.reserveCapacity(pageCount)

        for index in 0..<pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw CompressionError.encodingFailed }
            let kind = PDFSafety.kind(of: document, page: page)
            switch kind {
            case .digital, .hybrid, .scanned:
                kinds.append(kind)
            case .signed, .encrypted, .unsupported:
                throw CompressionError.invalidInput
            }
            progress?(Self.progress(completed: index + 1, total: pageCount, start: 0, end: 0.1))
        }

        let scannedIndexes = kinds.enumerated().compactMap { $0.element == .scanned ? $0.offset : nil }
        let output: Data
        let usedMRC: Bool
        let usedFallback: Bool
        let candidates: Int
        let codec: String

        if scannedIndexes.isEmpty {
            progress?(0.5)
            guard let rewritten = PDFObjectOptimizer.rewrite(document, mode: mode) else {
                throw CompressionError.encodingFailed
            }
            output = PDFObjectOptimizer.preferredData(rewritten: rewritten, original: originalData)
            usedMRC = false
            usedFallback = output.count == originalData.count && rewritten.count >= originalData.count
            candidates = 1
            codec = "pdf-objects"
        } else if scannedIndexes.count == pageCount {
            let raster = try await compressScannedDocument(
                document, mode: mode, originalBytes: originalData.count, progress: progress)
            progress?(1)
            return raster
        } else {
            let mixed = try await compressMixedDocument(
                document, kinds: kinds, mode: mode, original: originalData, progress: progress)
            output = mixed.data
            usedMRC = mixed.usedMRC
            usedFallback = mixed.usedFallback
            candidates = mixed.candidates
            codec = mixed.usedMRC ? "mrc-pdf" : "pdf-objects"
        }

        progress?(1)
        let duration = ContinuousClock.now - started
        return (
            output,
            CompressionResult(
                originalBytes: originalData.count,
                compressedBytes: output.count,
                qualityReport: nil,
                processingDuration: duration,
                usedMRC: usedMRC,
                usedFallback: usedFallback,
                candidateCount: candidates,
                selectedCodec: codec
            )
        )
    }

    private func compressScannedDocument(
        _ document: PDFDocument,
        mode: CompressionMode,
        originalBytes: Int,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> (Data, CompressionResult) {
        let started = ContinuousClock.now
        let pageCount = document.pageCount
        var usedMRC = false
        var usedFallback = false
        var candidates = 0
        var lastReport: QualityReport?

        let data = NSMutableData()
        guard
            let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw CompressionError.encodingFailed }

        let batchSize = Self.rasterConcurrency
        var index = 0
        while index < pageCount {
            try Task.checkCancellation()
            let end = min(index + batchSize, pageCount)
            var batch: [(image: CGImage, size: CGSize)] = []
            batch.reserveCapacity(end - index)
            for pageIndex in index..<end {
                guard let page = document.page(at: pageIndex) else { throw CompressionError.encodingFailed }
                let box = page.bounds(for: .cropBox)
                let pageSize = RotationAngle(normalizing: page.rotation).rotatedSize(box.size)
                guard pageSize.width > 0, pageSize.height > 0 else { throw CompressionError.invalidInput }
                guard let image = PDFPageExporter.render(page) else { throw CompressionError.encodingFailed }
                batch.append((image, pageSize))
            }

            let compressed = try await Self.compressRasterBatch(batch, mode: mode)
            for item in compressed {
                usedMRC = usedMRC || item.mrc
                usedFallback = usedFallback || item.result.usedFallback
                candidates += item.result.candidateCount
                lastReport = item.result.qualityReport ?? lastReport
                try Self.drawPDFPage(item.data, into: context)
            }
            index = end
            progress?(Self.progress(completed: index, total: pageCount, start: 0.1, end: 1))
        }
        context.closePDF()
        let duration = ContinuousClock.now - started
        let output = data as Data
        return (
            output,
            CompressionResult(
                originalBytes: originalBytes,
                compressedBytes: output.count,
                qualityReport: lastReport,
                processingDuration: duration,
                usedMRC: usedMRC,
                usedFallback: usedFallback,
                candidateCount: candidates,
                selectedCodec: usedMRC ? "mrc-pdf" : "jpeg-pdf"
            )
        )
    }

    private func compressMixedDocument(
        _ document: PDFDocument,
        kinds: [PDFPageKind],
        mode: CompressionMode,
        original: Data,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> (data: Data, usedMRC: Bool, usedFallback: Bool, candidates: Int) {
        let output = PDFDocument()
        output.documentAttributes = document.documentAttributes
        var retained: [PDFDocument] = [document]
        var usedMRC = false
        var usedFallback = false
        var candidates = 0
        let pageCount = document.pageCount

        for index in 0..<pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { throw CompressionError.encodingFailed }
            switch kinds[index] {
            case .digital, .hybrid:
                guard let copy = page.copy() as? PDFPage else { throw CompressionError.encodingFailed }
                output.insert(copy, at: output.pageCount)
            case .scanned:
                let box = page.bounds(for: .cropBox)
                let pageSize = RotationAngle(normalizing: page.rotation).rotatedSize(box.size)
                guard pageSize.width > 0, pageSize.height > 0 else { throw CompressionError.invalidInput }
                guard let image = PDFPageExporter.render(page) else { throw CompressionError.encodingFailed }
                let classification = ContentClassifier.classify(image)
                let (pageData, result, mrc) = try await RateDistortionOptimizer.compressRasterPDFPage(
                    image, pageSize: pageSize, mode: mode, text: nil, classification: classification)
                guard let pageDoc = PDFDocument(data: pageData), let compressed = pageDoc.page(at: 0) else {
                    throw CompressionError.encodingFailed
                }
                retained.append(pageDoc)
                output.insert(compressed, at: output.pageCount)
                usedMRC = usedMRC || mrc
                usedFallback = usedFallback || result.usedFallback
                candidates += result.candidateCount
            case .signed, .encrypted, .unsupported:
                throw CompressionError.invalidInput
            }
            progress?(Self.progress(completed: index + 1, total: pageCount, start: 0.1, end: 0.9))
        }
        let rewritten = PDFObjectOptimizer.rewrite(output, mode: mode)
        _ = retained
        return (
            PDFObjectOptimizer.preferredData(rewritten: rewritten, original: original),
            usedMRC,
            usedFallback,
            candidates
        )
    }

    private static let rasterConcurrency = 3

    private static func compressRasterBatch(
        _ batch: [(image: CGImage, size: CGSize)],
        mode: CompressionMode
    ) async throws -> [(data: Data, result: CompressionResult, mrc: Bool)] {
        try await withThrowingTaskGroup(
            of: (Int, Data, CompressionResult, Bool).self
        ) { group in
            for (offset, item) in batch.enumerated() {
                group.addTask {
                    let classification = ContentClassifier.classify(item.image)
                    let (data, result, mrc) = try await RateDistortionOptimizer.compressRasterPDFPage(
                        item.image, pageSize: item.size, mode: mode, text: nil, classification: classification)
                    return (offset, data, result, mrc)
                }
            }
            var ordered = Array<(data: Data, result: CompressionResult, mrc: Bool)?>(
                repeating: nil, count: batch.count)
            for try await (offset, data, result, mrc) in group {
                ordered[offset] = (data, result, mrc)
            }
            return try ordered.map { item in
                guard let item else { throw CompressionError.encodingFailed }
                return item
            }
        }
    }

    private static func drawPDFPage(_ pageData: Data, into context: CGContext) throws {
        guard let compressedPage = CGPDFDocument(CGDataProvider(data: pageData as CFData)!),
            let pdfPage = compressedPage.page(at: 1)
        else { throw CompressionError.encodingFailed }
        var mediaBox = pdfPage.getBoxRect(.mediaBox)
        context.beginPage(mediaBox: &mediaBox)
        context.drawPDFPage(pdfPage)
        context.endPage()
    }

    private static func progress(completed: Int, total: Int, start: Double, end: Double) -> Double {
        guard total > 0 else { return end }
        let fraction = Double(completed) / Double(total)
        return start + (end - start) * fraction
    }
}
