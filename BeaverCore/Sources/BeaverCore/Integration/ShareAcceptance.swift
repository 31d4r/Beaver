import Foundation
import UniformTypeIdentifiers

/// Files the Share Extension and inbox import accept: PDFs and Beaver image types.
public enum ShareAcceptance: Sendable {
    public static func accepts(_ url: URL) -> Bool {
        DroppedFileKind.pdf.accepts(url) || DroppedFileKind.image.accepts(url)
    }

    public static func filter(_ urls: [URL]) -> [URL] {
        urls.filter(accepts)
    }

    public static func accepts(_ type: UTType) -> Bool {
        DroppedFileKind.pdf.accepts(type) || DroppedFileKind.image.accepts(type)
    }
}
