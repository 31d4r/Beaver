import Foundation
import PDFKit

/// Rewrites a PDF with PDFKit image write options. Text, vectors, and page boxes stay in place.
/// Pages are copied into a new document first. PDFKit ignores image options on an unmodified document.
enum PDFObjectOptimizer {
    static func writeOptionSets(for mode: CompressionMode) -> [[PDFDocumentWriteOption: Any]] {
        switch mode {
        case .lossless:
            return [[:]]
        case .adaptive:
            return [
                [.optimizeImagesForScreenOption: true],
                [.saveImagesAsJPEGOption: true],
            ]
        case .maximum:
            return [
                [
                    .saveImagesAsJPEGOption: true,
                    .optimizeImagesForScreenOption: true,
                ],
                [.optimizeImagesForScreenOption: true],
                [.saveImagesAsJPEGOption: true],
            ]
        }
    }

    static func rewrite(_ document: PDFDocument, mode: CompressionMode) -> Data? {
        guard let rebuilt = rebuiltDocument(document) else { return nil }
        var smallest: Data?
        for options in writeOptionSets(for: mode) {
            guard let data = rebuilt.dataRepresentation(options: options) else { continue }
            if let current = smallest {
                if data.count < current.count {
                    smallest = data
                }
            } else {
                smallest = data
            }
        }
        return smallest
    }

    /// Keeps `original` when the rewrite is missing or not smaller.
    static func preferredData(rewritten: Data?, original: Data) -> Data {
        guard let rewritten, rewritten.count < original.count else { return original }
        return rewritten
    }

    private static func rebuiltDocument(_ document: PDFDocument) -> PDFDocument? {
        let copy = PDFDocument()
        copy.documentAttributes = document.documentAttributes
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index)?.copy() as? PDFPage else { return nil }
            copy.insert(page, at: copy.pageCount)
        }
        guard copy.pageCount == document.pageCount else { return nil }
        return copy
    }
}
