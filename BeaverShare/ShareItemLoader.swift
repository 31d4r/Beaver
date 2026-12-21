import BeaverCore
import Foundation
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Reads PDFs and images from a share request and copies them into the App Group inbox.
enum ShareItemLoader {
    @MainActor
    static func loadFiles(from items: [NSExtensionItem]) async -> [URL] {
        var urls: [URL] = []
        for item in items {
            for provider in item.attachments ?? [] {
                if urls.count >= BeaverIntegration.maxInputs { return urls }
                if let url = await loadFile(from: provider) {
                    urls.append(url)
                }
            }
        }
        return ShareAcceptance.filter(urls)
    }

    @MainActor
    private static func loadFile(from provider: NSItemProvider) async -> URL? {
        let typeIdentifiers = [
            UTType.pdf.identifier,
            UTType.image.identifier,
            UTType.fileURL.identifier,
        ]
        for identifier in typeIdentifiers where provider.hasItemConformingToTypeIdentifier(identifier) {
            if let url = await loadFileRepresentation(provider, typeIdentifier: identifier) {
                return url
            }
        }
        return nil
    }

    @MainActor
    private static func loadFileRepresentation(
        _ provider: NSItemProvider, typeIdentifier: String
    ) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                continuation.resume(returning: url.flatMap(Self.copyToTemporary))
            }
        }
    }

    private static func copyToTemporary(_ source: URL) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: destination)
            return ShareAcceptance.accepts(destination) ? destination : nil
        } catch {
            return nil
        }
    }
}
