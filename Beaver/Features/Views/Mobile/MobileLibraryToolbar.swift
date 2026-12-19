#if os(iOS)
import SwiftUI

/// Select on the Library list, then X, Share and Delete while choosing saved files.
struct MobileLibraryToolbar: ToolbarContent {
    @Binding var isSelecting: Bool
    let selectedCount: Int
    let onShare: () -> Void
    let onDelete: () -> Void

    private var layout: MobileLibraryToolbarLayout { MobileLibraryToolbarLayout(isSelecting: isSelecting) }

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if layout.showsDismiss {
                Button {
                    isSelecting = false
                } label: {
                    Image(systemName: DesignSystem.Icons.dismiss)
                }
                .accessibilityLabel(DesignSystem.Mobile.cancel)
                .accessibilityHint(DesignSystem.Mobile.libraryDismissHelp)
            } else if layout.showsSelect {
                Button(DesignSystem.Mobile.select) { isSelecting = true }
                    .accessibilityHint(DesignSystem.Mobile.librarySelectHelp)
            }
        }
        if layout.showsShareAndDelete {
            ToolbarItemGroup(placement: .bottomBar) {
                Button(action: onShare) {
                    Label(DesignSystem.Mobile.share, systemImage: DesignSystem.Icons.share)
                }
                .accessibilityHint(DesignSystem.Mobile.libraryShareHelp)
                .disabled(selectedCount == 0)
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Label(DesignSystem.Mobile.deleteExport, systemImage: DesignSystem.Icons.remove)
                }
                .accessibilityHint(DesignSystem.Mobile.libraryDeleteHelp)
                .disabled(selectedCount == 0)
            }
        }
    }
}
#endif
