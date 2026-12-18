#if os(iOS)
import BeaverCore
import Foundation
import UniformTypeIdentifiers

/// A PDF or image saved in Beaver's Documents folder: a scan in Documents itself, or a file
/// from an export in one of the `export-*` folders.
struct ExportedDocument: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let exportedAt: Date
    let fileSize: Int64?
    let isPDF: Bool

    var id: URL { url }
}

/// Reads, renames and deletes PDFs and images saved in Beaver's Documents folder.
@MainActor
struct ExportedDocumentStore {
    private let directory: URL?

    init(directory: URL? = nil) {
        self.directory = directory
    }

    private var documentsFolder: URL? {
        directory ?? DocumentsSaveLocationService.documentsDirectory
    }

    /// Returns PDFs and images in Documents and in `export-*` subfolders, newest first.
    func loadDocuments() -> [ExportedDocument] {
        guard let documents = documentsFolder else { return [] }
        let fileManager = FileManager.default
        let folderKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isHiddenKey]
        let fileKeys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .isHiddenKey,
            .contentModificationDateKey,
            .creationDateKey,
            .fileSizeKey,
        ]

        guard
            let topEntries = try? fileManager.contentsOfDirectory(
                at: documents,
                includingPropertiesForKeys: Array(folderKeys.union(fileKeys)),
                options: [.skipsHiddenFiles]
            )
        else { return [] }

        var results: [ExportedDocument] = []

        for entry in topEntries {
            guard let values = try? entry.resourceValues(forKeys: folderKeys) else { continue }

            if values.isDirectory == true {
                guard entry.lastPathComponent.hasPrefix(DocumentsSaveLocationService.exportFolderPrefix)
                else { continue }

                guard
                    let files = try? fileManager.contentsOfDirectory(
                        at: entry,
                        includingPropertiesForKeys: Array(fileKeys),
                        options: [.skipsHiddenFiles]
                    )
                else { continue }

                for fileURL in files {
                    if let document = document(at: fileURL, fileKeys: fileKeys) {
                        results.append(document)
                    }
                }
            } else if let document = document(at: entry, fileKeys: fileKeys) {
                results.append(document)
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.exportedAt != rhs.exportedAt {
                return lhs.exportedAt > rhs.exportedAt
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Deletes the saved document from disk and removes its parent `export-*` folder if empty.
    func delete(_ document: ExportedDocument) throws {
        let fileManager = FileManager.default
        let fileURL = document.url
        try fileManager.removeItem(at: fileURL)

        guard let documents = documentsFolder else { return }
        let parent = fileURL.deletingLastPathComponent()
        guard
            parent.deletingLastPathComponent().standardizedFileURL.path == documents.standardizedFileURL.path,
            parent.lastPathComponent.hasPrefix(DocumentsSaveLocationService.exportFolderPrefix),
            let remaining = try? fileManager.contentsOfDirectory(atPath: parent.path),
            remaining.isEmpty
        else { return }

        try? fileManager.removeItem(at: parent)
    }

    /// Renames the saved document on disk, keeping its original file extension if omitted.
    func rename(_ document: ExportedDocument, to rawName: String) throws -> ExportedDocument {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }

        let originalExtension = document.url.pathExtension
        let finalName: String
        if !originalExtension.isEmpty && URL(filePath: trimmed).pathExtension.isEmpty {
            finalName = "\(trimmed).\(originalExtension)"
        } else {
            finalName = trimmed
        }

        let destination = document.url.deletingLastPathComponent().appendingPathComponent(finalName)
        if destination.standardizedFileURL == document.url.standardizedFileURL {
            return document
        }

        try FileManager.default.moveItem(at: document.url, to: destination)

        return ExportedDocument(
            url: destination,
            name: destination.lastPathComponent,
            exportedAt: document.exportedAt,
            fileSize: document.fileSize,
            isPDF: destination.pathExtension.lowercased() == "pdf"
        )
    }

    private func document(at fileURL: URL, fileKeys: Set<URLResourceKey>) -> ExportedDocument? {
        guard
            let fileValues = try? fileURL.resourceValues(forKeys: fileKeys),
            fileValues.isRegularFile == true,
            fileValues.isHidden != true,
            isLibraryFile(fileURL)
        else { return nil }

        let date = fileValues.contentModificationDate ?? fileValues.creationDate ?? .distantPast
        let size = fileValues.fileSize.map { Int64($0) }
        let isPDF = fileURL.pathExtension.lowercased() == "pdf"

        return ExportedDocument(
            url: fileURL,
            name: fileURL.lastPathComponent,
            exportedAt: date,
            fileSize: size,
            isPDF: isPDF
        )
    }

    /// PDFs and images Beaver can open. Falls back to the file extension when the content
    /// type on disk does not match the name.
    private func isLibraryFile(_ url: URL) -> Bool {
        if DroppedFileKind.pdf.accepts(url) || DroppedFileKind.image.accepts(url) {
            return true
        }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return DroppedFileKind.pdf.accepts(type) || DroppedFileKind.image.accepts(type)
    }
}
#endif
