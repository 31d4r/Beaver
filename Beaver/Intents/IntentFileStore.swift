import AppIntents
import BeaverCore
import Foundation
import UniformTypeIdentifiers

enum IntentFileStore {
    static func localURL(for file: IntentFile) throws -> URL {
        if let url = file.fileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = folder.appendingPathComponent(
                file.filename.isEmpty ? url.lastPathComponent : file.filename)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            return destination
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = file.filename.isEmpty ? "Shared" : file.filename
        let destination = folder.appendingPathComponent(name)
        try file.data.write(to: destination)
        return destination
    }

    static func outputDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "BeaverIntents", isDirectory: true
        ).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func intentFile(at url: URL, type: UTType) -> IntentFile {
        IntentFile(fileURL: url, filename: url.lastPathComponent, type: type)
    }
}

enum IntentCompressionMode: String, AppEnum {
    case lossless
    case adaptive
    case maximum

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Compression"

    static let caseDisplayRepresentations: [IntentCompressionMode: DisplayRepresentation] = [
        .lossless: "Lossless",
        .adaptive: "Smart Compression",
        .maximum: "Maximum Compression",
    ]

    var mode: CompressionMode {
        switch self {
        case .lossless: return .lossless
        case .adaptive: return .adaptive
        case .maximum: return .maximum
        }
    }
}

enum IntentImageFormat: String, AppEnum {
    case png
    case jpeg

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Format"

    static let caseDisplayRepresentations: [IntentImageFormat: DisplayRepresentation] = [
        .png: "PNG",
        .jpeg: "JPEG",
    ]

    var format: PageExportFormat {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        }
    }
}

struct BeaverIntentError: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource {
        LocalizedStringResource("intent.failed", defaultValue: "Beaver could not finish that action.")
    }
}
