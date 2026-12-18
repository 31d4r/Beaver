import BeaverCore
import Foundation
import UniformTypeIdentifiers

/// What the system file importer is currently being shown for.
enum FileImportRequest: Equatable, Sendable {
    /// PDFs and images to add.
    case files
    /// One PDF to compress and save into Beaver's folder.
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
        case .compressPDF: return DesignSystem.Mobile.compressPDF
        case .splitDestination: return DesignSystem.FileNames.saveSplitPDFsPrompt
        }
    }
}
