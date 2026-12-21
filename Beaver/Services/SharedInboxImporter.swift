import BeaverCore
import Foundation

/// Moves Share Extension inbox files into Beaver's imported-file folder so the workspace
/// can keep them after the inbox is cleared.
enum SharedInboxImporter {
    static func takePending(
        from inbox: SharedInbox,
        into importedDirectory: URL = ImportedFileStorage.directory
    ) throws -> (copies: [URL], originals: [URL]) {
        let originals = inbox.pendingFiles()
        guard !originals.isEmpty else { return ([], []) }
        try FileManager.default.createDirectory(at: importedDirectory, withIntermediateDirectories: true)
        var copies: [URL] = []
        for url in originals {
            let folder = importedDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: destination)
            copies.append(destination)
        }
        return (copies, originals)
    }
}
