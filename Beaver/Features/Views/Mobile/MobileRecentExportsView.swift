#if os(iOS)
import BeaverCore
import ImageIO
import SwiftUI

/// List of documents recently exported through Beaver, shown on the first screen when the
/// workspace is empty. Tapping opens Quick Look; swiping left deletes with confirmation.
/// PDF rows also offer Edit, which opens the same review used after scanning.
struct MobileRecentExportsView: View {
    let documents: [ExportedDocument]
    let onSelect: (ExportedDocument) -> Void
    let onRename: (ExportedDocument, String) -> Void
    let onEdit: (ExportedDocument) -> Void
    let onDelete: (ExportedDocument) -> Void

    @State private var documentPendingDeletion: ExportedDocument?
    @State private var documentPendingRename: ExportedDocument?
    @State private var renameText = ""

    private var isDeleteAlertPresented: Binding<Bool> {
        Binding(
            get: { documentPendingDeletion != nil },
            set: { if !$0 { documentPendingDeletion = nil } }
        )
    }

    private var isRenameAlertPresented: Binding<Bool> {
        Binding(
            get: { documentPendingRename != nil },
            set: { if !$0 { documentPendingRename = nil } }
        )
    }

    var body: some View {
        List {
            ForEach(documents) { document in
                Button {
                    onSelect(document)
                } label: {
                    ExportedDocumentRow(document: document)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        documentPendingDeletion = document
                    } label: {
                        Label(DesignSystem.Mobile.deleteExport, systemImage: "trash")
                    }
                    if document.isPDF {
                        Button {
                            onEdit(document)
                        } label: {
                            Label(DesignSystem.Mobile.editExport, systemImage: "pencil")
                        }
                    }
                }
                .contextMenu {
                    ShareLink(item: document.url) {
                        Label(DesignSystem.Mobile.share, systemImage: "square.and.arrow.up")
                    }
                    Button {
                        renameText = document.url.deletingPathExtension().lastPathComponent
                        documentPendingRename = document
                    } label: {
                        Label(DesignSystem.Mobile.renameExport, systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        documentPendingDeletion = document
                    } label: {
                        Label(DesignSystem.Mobile.deleteExport, systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .alert(
            DesignSystem.Mobile.renameExportTitle,
            isPresented: isRenameAlertPresented,
            presenting: documentPendingRename
        ) { document in
            TextField(DesignSystem.Mobile.renameExportPlaceholder, text: $renameText)
            Button(DesignSystem.Mobile.renameExport) {
                let newName = renameText
                documentPendingRename = nil
                onRename(document, newName)
            }
            Button(DesignSystem.Mobile.cancel, role: .cancel) {
                documentPendingRename = nil
            }
        }
        .alert(
            DesignSystem.Mobile.deleteExportTitle,
            isPresented: isDeleteAlertPresented,
            presenting: documentPendingDeletion
        ) { document in
            Button(DesignSystem.Mobile.deleteExport, role: .destructive) {
                documentPendingDeletion = nil
                onDelete(document)
            }
            Button(DesignSystem.Mobile.cancel, role: .cancel) {
                documentPendingDeletion = nil
            }
        } message: { document in
            Text(DesignSystem.Mobile.deleteExportMessage(document.name))
        }
    }
}

private struct ExportedDocumentRow: View {
    let document: ExportedDocument

    var body: some View {
        HStack(spacing: DesignSystem.Spacing.medium) {
            ExportedDocumentThumbnail(document: document)
                .frame(width: Constants.thumbnailWidth, height: Constants.thumbnailHeight)

            VStack(alignment: .leading, spacing: Constants.metadataSpacing) {
                Text(document.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                HStack(spacing: Constants.detailSpacing) {
                    Text(document.exportedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    if let fileSize = document.fileSize {
                        Text("·")
                        Text(ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))
                    }
                }
                .font(.caption)
                .foregroundStyle(DesignSystem.Colors.supporting)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Constants.rowVerticalPadding)
        .contentShape(Rectangle())
    }
}

private struct ExportedDocumentThumbnail: View {
    let document: ExportedDocument

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var image: CGImage?
    @State private var isLoading = false

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: Constants.cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Constants.cornerRadius, style: .continuous)
                            .strokeBorder(
                                contrast == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.separator),
                                lineWidth: contrast == .increased ? 1 : Constants.hairline
                            )
                    }
                    .shadow(color: .black.opacity(Constants.shadowOpacity), radius: Constants.shadowRadius, y: 1)
            } else if isLoading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: document.isPDF ? DesignSystem.Icons.unreadable : DesignSystem.Icons.image)
                    .font(.title3)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: document.url) {
            isLoading = image == nil
            if document.isPDF {
                let preview = await Previews.cache.preview(
                    for: document.url,
                    maxPixelSize: Constants.thumbnailPixelSize
                )
                image = preview.image
            } else {
                image = await Self.loadImageThumbnail(for: document.url, maxPixelSize: Constants.thumbnailPixelSize)
            }
            isLoading = false
        }
    }

    @concurrent
    private static func loadImageThumbnail(for url: URL, maxPixelSize: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

private enum Constants {
    static let thumbnailWidth: CGFloat = 44
    static let thumbnailHeight: CGFloat = 56
    static let thumbnailPixelSize: Int = 180
    static let cornerRadius: CGFloat = 4
    static let hairline: CGFloat = 0.5
    static let shadowOpacity: Double = 0.14
    static let shadowRadius: CGFloat = 2
    static let metadataSpacing: CGFloat = 4
    static let detailSpacing: CGFloat = 6
    static let rowVerticalPadding: CGFloat = 4
}
#endif
