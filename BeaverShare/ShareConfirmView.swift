import SwiftUI

struct ShareConfirmView: View {
    let fileNames: [String]
    let onCancel: () -> Void
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "share.confirmTitle", defaultValue: "Add to Beaver"))
                .font(.headline)
            if fileNames.isEmpty {
                Text(String(localized: "share.noFiles", defaultValue: "No PDFs or images to add."))
                    .foregroundStyle(.secondary)
            } else {
                Text(
                    String(
                        localized: "share.confirmMessage",
                        defaultValue:
                            "Beaver copies these files and opens them. The originals are not changed.")
                )
                .foregroundStyle(.secondary)
                ForEach(fileNames, id: \.self) { name in
                    Text(name)
                }
            }
            HStack {
                Spacer()
                Button(String(localized: "share.cancel", defaultValue: "Cancel"), action: onCancel)
                Button(String(localized: "share.openInBeaver", defaultValue: "Open in Beaver"), action: onOpen)
                    .disabled(fileNames.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 320)
    }
}
