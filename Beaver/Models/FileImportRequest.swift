import BeaverCore
import Foundation
import UniformTypeIdentifiers

/// What the system file importer is currently being shown for.
enum FileImportRequest: Equatable, Sendable {
    /// PDFs and images to add.
    case files
    /// One PDF to compress and save as a smaller copy.
    case compressPDF
    /// A folder to save the pages of these files into.
    case splitDestination([ExportSource])

    var allowedContentTypes: [UTType] {
        switch self {
        case .files: return [.pdf] + SupportedImageType.allUTTypes
        case .compressPDF: return [.pdf]
        case .splitDestination: return [.folder]
        }
    }

    /// Types for SwiftUI's `fileImporter`. An empty list makes SwiftUI log that no files can be selected.
    static func allowedContentTypes(for request: FileImportRequest?) -> [UTType] {
        request?.allowedContentTypes ?? files.allowedContentTypes
    }

    var allowsMultipleSelection: Bool {
        switch self {
        case .files: return true
        case .compressPDF, .splitDestination: return false
        }
    }

    /// The importer's confirm button label, or `nil` for the system default.
    var confirmationLabel: String? {
        switch self {
        case .files: return DesignSystem.FileNames.addFilesPrompt
        case .compressPDF: return DesignSystem.Actions.compressPDF
        case .splitDestination: return DesignSystem.FileNames.saveSplitPDFsPrompt
        }
    }
}
