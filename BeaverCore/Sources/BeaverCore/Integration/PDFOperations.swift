import Foundation
import PDFKit

/// Why a Shortcuts or library PDF operation could not finish.
public enum PDFOperationError: Error, Equatable, Sendable {
    case tooManyInputs
    case tooManyPages
    case fileTooLarge
    case locked
    case unreadable
    case invalidPages
    case emptyInput
    case writeFailed
}

/// Headless PDF operations used by Shortcuts and the public library facade.
public struct PDFOperations: Sendable {
    private let pdfService: PDFService
    private let imageService: ImageService
    private let pageExporter: PDFPageExporter
    private let writer: PDFFileWriterService
    private let fileIO: FileIOService

    public init(
        pdfService: PDFService = PDFService(),
        imageService: ImageService = ImageService(),
        pageExporter: PDFPageExporter = PDFPageExporter(),
        writer: PDFFileWriterService = PDFFileWriterService(),
        fileIO: FileIOService = FileIOService()
    ) {
        self.pdfService = pdfService
        self.imageService = imageService
        self.pageExporter = pageExporter
        self.writer = writer
        self.fileIO = fileIO
    }

    public func merge(urls: [URL], to destination: URL) throws {
        try validateInputs(urls)
        let result = pdfService.mergePDFs(urls: urls, rotations: urls.map { _ in .none })
        guard let document = result.document else { throw PDFOperationError.unreadable }
        try writer.savePDFDocument(document, to: destination)
    }

    public func split(url: URL, into directory: URL) throws -> [URL] {
        try validateInputs([url])
        let document = try openPDF(url)
        try validatePageCount(document.pageCount)
        let result = pdfService.splitPDF(urls: [url], rotations: [.none])
        guard !result.pages.isEmpty else { throw PDFOperationError.unreadable }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let saved = writer.savePDFDocuments(result.pages, to: directory)
        guard saved.failureCount == 0 else { throw PDFOperationError.writeFailed }
        return saved.savedURLs
    }

    /// `pages` are 1-based and kept in the given order.
    public func extract(url: URL, pages: [Int], to destination: URL) throws {
        try validateInputs([url])
        let document = try openPDF(url)
        try validatePageCount(document.pageCount)
        let zeroBased = try zeroBasedPages(pages, pageCount: document.pageCount)
        let extracted = try pageExporter.extractPDF(
            PageExportSource(url: url, pages: zeroBased))
        try writer.savePDFDocument(extracted, to: destination)
    }

    public func compress(
        url: URL,
        mode: CompressionMode,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Data {
        try validateInputs([url])
        _ = try openPDF(url)
        let (data, _) = try await BACEEngine().compressPDF(at: url, mode: mode, progress: progress)
        return data
    }

    public func imagesToPDF(
        urls: [URL],
        compression: CompressionMode,
        to destination: URL
    ) async throws {
        try validateInputs(urls)
        let result = await imageService.convertImagesToPDF(
            imageUrls: urls,
            rotations: urls.map { _ in .zero },
            recognizeText: false,
            compression: compression
        )
        guard let document = result.document else { throw PDFOperationError.unreadable }
        try writer.savePDFDocument(document, to: destination)
    }

    /// `pages` are 1-based. Writes one image per page into `directory`.
    public func pdfToImages(
        url: URL,
        pages: [Int]?,
        format: PageExportFormat,
        compression: CompressionMode,
        into directory: URL
    ) async throws -> [URL] {
        try validateInputs([url])
        guard format.isImage else { throw PDFOperationError.unreadable }
        let document = try openPDF(url)
        try validatePageCount(document.pageCount)
        let selected: [Int]
        if let pages {
            selected = try zeroBasedPages(pages, pageCount: document.pageCount)
        } else {
            selected = Array(0..<document.pageCount)
        }
        let prepared = try pageExporter.prepare(PageExportSource(url: url, pages: selected))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var outputs: [URL] = []
        let stem = url.deletingPathExtension().lastPathComponent
        for (index, page) in prepared.pages {
            guard
                let data = await pageExporter.imageData(
                    for: page, format: format, compression: compression)
            else { throw PDFOperationError.writeFailed }
            let name = "\(stem)_page-\(index + 1).\(format.fileExtension)"
            let output = directory.appendingPathComponent(name)
            try fileIO.write(data: data, to: output)
            outputs.append(output)
        }
        return outputs
    }

    private func validateInputs(_ urls: [URL]) throws {
        guard !urls.isEmpty else { throw PDFOperationError.emptyInput }
        guard urls.count <= BeaverIntegration.maxInputs else { throw PDFOperationError.tooManyInputs }
        var total = 0
        for url in urls {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= BeaverIntegration.maxFileBytes else { throw PDFOperationError.fileTooLarge }
            total += size
            guard total <= BeaverIntegration.maxTotalBytes else { throw PDFOperationError.fileTooLarge }
        }
    }

    private func openPDF(_ url: URL) throws -> PDFDocument {
        do {
            return try pageExporter.open(url)
        } catch PageExportError.locked {
            throw PDFOperationError.locked
        } catch {
            throw PDFOperationError.unreadable
        }
    }

    private func validatePageCount(_ count: Int) throws {
        guard count > 0 else { throw PDFOperationError.unreadable }
        guard count <= BeaverIntegration.maxPages else { throw PDFOperationError.tooManyPages }
    }

    private func zeroBasedPages(_ pages: [Int], pageCount: Int) throws -> [Int] {
        guard !pages.isEmpty else { throw PDFOperationError.invalidPages }
        var seen = Set<Int>()
        var zeroBased: [Int] = []
        for page in pages {
            guard page >= 1, page <= pageCount, seen.insert(page).inserted else {
                throw PDFOperationError.invalidPages
            }
            zeroBased.append(page - 1)
        }
        return zeroBased
    }
}
