import AppIntents
import BeaverCore
import Foundation
import UniformTypeIdentifiers

struct MergePDFsIntent: AppIntent {
    static let title: LocalizedStringResource = "Merge PDFs"
    static let description = IntentDescription("Merges PDFs in order into a new PDF. Originals are not changed.")

    @Parameter(title: "Files")
    var files: [IntentFile]

    static var parameterSummary: some ParameterSummary {
        Summary("Merge \(\.$files)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let urls = try files.map { try IntentFileStore.localURL(for: $0) }
        let directory = try IntentFileStore.outputDirectory()
        let output = directory.appendingPathComponent("merged.pdf")
        do {
            try PDFOperations().merge(urls: urls, to: output)
        } catch {
            throw BeaverIntentError()
        }
        return .result(value: IntentFileStore.intentFile(at: output, type: .pdf))
    }
}

struct SplitPDFIntent: AppIntent {
    static let title: LocalizedStringResource = "Split PDF"
    static let description = IntentDescription("Writes one PDF per page. The original is not changed.")

    @Parameter(title: "PDF")
    var file: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Split \(\.$file)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let url = try IntentFileStore.localURL(for: file)
        let directory = try IntentFileStore.outputDirectory()
        do {
            let outputs = try PDFOperations().split(url: url, into: directory)
            return .result(value: outputs.map { IntentFileStore.intentFile(at: $0, type: .pdf) })
        } catch {
            throw BeaverIntentError()
        }
    }
}

struct ExtractPagesIntent: AppIntent {
    static let title: LocalizedStringResource = "Extract Pages"
    static let description = IntentDescription(
        "Saves the chosen 1-based pages as a new PDF. The original is not changed.")

    @Parameter(title: "PDF")
    var file: IntentFile

    @Parameter(title: "Pages")
    var pages: [Int]

    static var parameterSummary: some ParameterSummary {
        Summary("Extract \(\.$pages) from \(\.$file)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let url = try IntentFileStore.localURL(for: file)
        let directory = try IntentFileStore.outputDirectory()
        let output = directory.appendingPathComponent("extracted.pdf")
        do {
            try PDFOperations().extract(url: url, pages: pages, to: output)
        } catch {
            throw BeaverIntentError()
        }
        return .result(value: IntentFileStore.intentFile(at: output, type: .pdf))
    }
}

struct CompressPDFIntent: AppIntent {
    static let title: LocalizedStringResource = "Compress PDF"
    static let description = IntentDescription("Saves a smaller copy of a PDF. The original is not changed.")

    @Parameter(title: "PDF")
    var file: IntentFile

    @Parameter(title: "Compression", default: .adaptive)
    var compression: IntentCompressionMode

    static var parameterSummary: some ParameterSummary {
        Summary("Compress \(\.$file) with \(\.$compression)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let url = try IntentFileStore.localURL(for: file)
        let directory = try IntentFileStore.outputDirectory()
        let output = directory.appendingPathComponent(
            url.deletingPathExtension().lastPathComponent + "-compressed.pdf")
        do {
            let data = try await PDFOperations().compress(url: url, mode: compression.mode)
            try data.write(to: output)
        } catch {
            throw BeaverIntentError()
        }
        return .result(value: IntentFileStore.intentFile(at: output, type: .pdf))
    }
}

struct ImagesToPDFIntent: AppIntent {
    static let title: LocalizedStringResource = "Images to PDF"
    static let description = IntentDescription("Converts images in order into one PDF.")

    @Parameter(title: "Files")
    var files: [IntentFile]

    @Parameter(title: "Compression", default: .adaptive)
    var compression: IntentCompressionMode

    static var parameterSummary: some ParameterSummary {
        Summary("Convert \(\.$files) to PDF with \(\.$compression)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let urls = try files.map { try IntentFileStore.localURL(for: $0) }
        let directory = try IntentFileStore.outputDirectory()
        let output = directory.appendingPathComponent("ConvertedImages.pdf")
        do {
            try await PDFOperations().imagesToPDF(
                urls: urls, compression: compression.mode, to: output)
        } catch {
            throw BeaverIntentError()
        }
        return .result(value: IntentFileStore.intentFile(at: output, type: .pdf))
    }
}

struct PDFToImagesIntent: AppIntent {
    static let title: LocalizedStringResource = "PDF to Images"
    static let description = IntentDescription("Saves PDF pages as PNG or JPEG images.")

    @Parameter(title: "PDF")
    var file: IntentFile

    @Parameter(title: "Pages")
    var pages: [Int]?

    @Parameter(title: "Format", default: .png)
    var format: IntentImageFormat

    @Parameter(title: "Compression", default: .adaptive)
    var compression: IntentCompressionMode

    static var parameterSummary: some ParameterSummary {
        Summary("Export \(\.$file) as \(\.$format)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let url = try IntentFileStore.localURL(for: file)
        let directory = try IntentFileStore.outputDirectory()
        do {
            let outputs = try await PDFOperations().pdfToImages(
                url: url,
                pages: pages,
                format: format.format,
                compression: compression.mode,
                into: directory
            )
            let type: UTType = format == .png ? .png : .jpeg
            return .result(value: outputs.map { IntentFileStore.intentFile(at: $0, type: type) })
        } catch {
            throw BeaverIntentError()
        }
    }
}

struct OpenFilesInBeaverIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Files in Beaver"
    static let description = IntentDescription("Opens PDFs and images in Beaver.")
    static let openAppWhenRun = true

    @Parameter(title: "Files")
    var files: [IntentFile]

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$files) in Beaver")
    }

    func perform() async throws -> some IntentResult {
        let urls = try files.map { try IntentFileStore.localURL(for: $0) }
        guard let inbox = SharedInbox.appGroup() else { throw BeaverIntentError() }
        _ = try inbox.enqueue(urls)
        return .result()
    }
}

#if os(iOS)
struct OpenScanIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan Document"
    static let description = IntentDescription("Opens Beaver to scan paper with the camera.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            IntegrationLaunch.openScan = true
        }
        return .result()
    }
}
#endif

struct BeaverShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: MergePDFsIntent(),
            phrases: ["Merge PDFs with \(.applicationName)"],
            shortTitle: "Merge PDFs",
            systemImageName: "arrow.triangle.merge"
        )
        AppShortcut(
            intent: CompressPDFIntent(),
            phrases: ["Compress a PDF with \(.applicationName)"],
            shortTitle: "Compress PDF",
            systemImageName: "rectangle.compress.vertical"
        )
        AppShortcut(
            intent: ImagesToPDFIntent(),
            phrases: ["Convert images to PDF with \(.applicationName)"],
            shortTitle: "Images to PDF",
            systemImageName: "photo.on.rectangle.angled"
        )
        #if os(iOS)
        AppShortcut(
            intent: OpenScanIntent(),
            phrases: ["Scan a document with \(.applicationName)"],
            shortTitle: "Scan Document",
            systemImageName: "doc.viewfinder"
        )
        #endif
    }
}
