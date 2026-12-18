import Foundation
import PDFKit

public enum PDFPageKind: Sendable, Equatable {
    case digital
    case scanned
    case hybrid
    case signed
    case encrypted
    case unsupported
}

public enum PDFSafety {
    public static func kind(of document: PDFDocument, page: PDFPage) -> PDFPageKind {
        if document.isEncrypted || document.isLocked { return .encrypted }
        if hasDigitalSignature(document) { return .signed }
        let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let annotations = page.annotations
        let hasForm = annotations.contains { $0.type == "Widget" }
        if hasForm { return .hybrid }
        if text.count > 40 {
            return annotations.isEmpty ? .digital : .hybrid
        }
        if text.isEmpty {
            return .scanned
        }
        return .hybrid
    }

    public static func allowsRewrite(_ document: PDFDocument) -> Bool {
        if document.isEncrypted || document.isLocked { return false }
        if hasDigitalSignature(document) { return false }
        return true
    }

    public static func hasDigitalSignature(_ document: PDFDocument) -> Bool {
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for annotation in page.annotations {
                let type = annotation.type ?? ""
                if type == "Sig"
                    || (type == "Widget"
                        && (annotation.fieldName?.localizedCaseInsensitiveContains("sign") ?? false))
                {
                    return true
                }
            }
        }
        return false
    }
}
