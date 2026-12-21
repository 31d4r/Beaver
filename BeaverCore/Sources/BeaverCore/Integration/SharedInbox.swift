import Foundation

/// Copies files other apps share into a folder Beaver can read, then lists and removes them.
public struct SharedInbox: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The App Group inbox, or `nil` when the group container is unavailable.
    public static func appGroup(
        fileManager: FileManager = .default
    ) -> SharedInbox? {
        guard
            let container = fileManager.containerURL(
                forSecurityApplicationGroupIdentifier: BeaverIntegration.appGroupID)
        else { return nil }
        return SharedInbox(
            directory: container.appendingPathComponent(
                BeaverIntegration.inboxFolderName, isDirectory: true))
    }

    /// Copies each accepted file into its own folder under the inbox and returns the copies.
    public func enqueue(_ urls: [URL], fileManager: FileManager = .default) throws -> [URL] {
        let accepted = ShareAcceptance.filter(urls)
        guard !accepted.isEmpty else { return [] }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var copies: [URL] = []
        for url in accepted.prefix(BeaverIntegration.maxInputs) {
            let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(url.lastPathComponent)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: url, to: destination)
            copies.append(destination)
        }
        return copies
    }

    /// Files waiting in the inbox, oldest folder first.
    public func pendingFiles(fileManager: FileManager = .default) -> [URL] {
        guard
            let folders = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        else { return [] }

        let ordered = folders.sorted { lhs, rhs in
            let left =
                (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? .distantPast
            let right =
                (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? .distantPast
            return left < right
        }

        var files: [URL] = []
        for folder in ordered {
            let isDirectory =
                (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDirectory else { continue }
            let children =
                (try? fileManager.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            files.append(contentsOf: ShareAcceptance.filter(children))
        }
        return files
    }

    /// Deletes inbox copies and the folders that hold them.
    public func remove(_ urls: [URL], fileManager: FileManager = .default) {
        for url in urls {
            let folder = url.deletingLastPathComponent()
            guard folder.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL
            else { continue }
            try? fileManager.removeItem(at: folder)
        }
    }
}
