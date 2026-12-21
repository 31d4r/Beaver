import Foundation

extension DesignSystem {
    enum Share {
        static var openInBeaver: String {
            String(localized: "share.openInBeaver", defaultValue: "Open in Beaver")
        }
        static var confirmTitle: String {
            String(localized: "share.confirmTitle", defaultValue: "Add to Beaver")
        }
        static var confirmMessage: String {
            String(
                localized: "share.confirmMessage",
                defaultValue: "Beaver copies these files and opens them. The originals are not changed.")
        }
        static var cancel: String {
            String(localized: "share.cancel", defaultValue: "Cancel")
        }
        static var noFiles: String {
            String(localized: "share.noFiles", defaultValue: "No PDFs or images to add.")
        }
        static var importFailed: String {
            String(localized: "share.importFailed", defaultValue: "Could not add the shared files.")
        }
    }

    enum ShortcutsIntent {
        static var mergePDFs: String {
            String(localized: "intent.mergePDFs", defaultValue: "Merge PDFs")
        }
        static var splitPDF: String {
            String(localized: "intent.splitPDF", defaultValue: "Split PDF")
        }
        static var extractPages: String {
            String(localized: "intent.extractPages", defaultValue: "Extract Pages")
        }
        static var compressPDF: String {
            String(localized: "intent.compressPDF", defaultValue: "Compress PDF")
        }
        static var imagesToPDF: String {
            String(localized: "intent.imagesToPDF", defaultValue: "Images to PDF")
        }
        static var pdfToImages: String {
            String(localized: "intent.pdfToImages", defaultValue: "PDF to Images")
        }
        static var openFiles: String {
            String(localized: "intent.openFiles", defaultValue: "Open Files in Beaver")
        }
        static var openScan: String {
            String(localized: "intent.openScan", defaultValue: "Scan Document")
        }
        static var files: String {
            String(localized: "intent.files", defaultValue: "Files")
        }
        static var pdf: String {
            String(localized: "intent.pdf", defaultValue: "PDF")
        }
        static var pages: String {
            String(localized: "intent.pages", defaultValue: "Pages")
        }
        static var compression: String {
            String(localized: "intent.compression", defaultValue: "Compression")
        }
        static var imageFormat: String {
            String(localized: "intent.imageFormat", defaultValue: "Format")
        }
        static var failed: String {
            String(localized: "intent.failed", defaultValue: "Beaver could not finish that action.")
        }
    }
}
