#if os(iOS)
import Foundation

/// A file exported through Beaver into one of the `export-*` folders in the app's Documents directory.
struct ExportedDocument: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let exportedAt: Date
    let fileSize: Int64?
    let isPDF: Bool

    var id: URL { url }
}

/// Reads and deletes documents exported through Beaver's `export-*` folders in Documents.
@MainActor
struct ExportedDocumentStore {
    private let directory: URL?

    init(directory: URL? = nil) {
        self.directory = directory
    }

    private var documentsFolder: URL? {
        directory ?? DocumentsSaveLocationService.documentsDirectory
    }

    /// Returns all regular, non-hidden files inside `export-*` subfolders of Documents, newest first.
    func loadDocuments() -> [ExportedDocument] {
        guard let documents = documentsFolder else { return [] }
        let fileManager = FileManager.default
        let folderKeys: Set<URLResourceKey> = [.isDirectoryKey, .nameKey]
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
                includingPropertiesForKeys: Array(folderKeys),
                options: [.skipsHiddenFiles]
            )
        else { return [] }

        var results: [ExportedDocument] = []

        for entry in topEntries {
            guard
                let values = try? entry.resourceValues(forKeys: folderKeys),
                values.isDirectory == true,
                entry.lastPathComponent.hasPrefix(DocumentsSaveLocationService.exportFolderPrefix)
            else { continue }

            guard
                let files = try? fileManager.contentsOfDirectory(
                    at: entry,
                    includingPropertiesForKeys: Array(fileKeys),
                    options: [.skipsHiddenFiles]
                )
            else { continue }

            for fileURL in files {
                guard
                    let fileValues = try? fileURL.resourceValues(forKeys: fileKeys),
                    fileValues.isRegularFile == true,
                    fileValues.isHidden != true
                else { continue }

                let date = fileValues.contentModificationDate ?? fileValues.creationDate ?? .distantPast
                let size = fileValues.fileSize.map { Int64($0) }
                let isPDF = fileURL.pathExtension.lowercased() == "pdf"

                results.append(
                    ExportedDocument(
                        url: fileURL,
                        name: fileURL.lastPathComponent,
                        exportedAt: date,
                        fileSize: size,
                        isPDF: isPDF
                    )
                )
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.exportedAt != rhs.exportedAt {
                return lhs.exportedAt > rhs.exportedAt
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Deletes the exported document from disk and removes its parent `export-*` folder if empty.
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

    /// Renames the exported document on disk, keeping its original file extension if omitted.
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
}
#endif
