import BeaverCore
import SwiftUI

/// Asks which compression to use before Convert or Scan writes a PDF.
struct CompressionSaveSheet: View {
    @State private var mode: CompressionMode
    let onCancel: () -> Void
    let onSave: (CompressionMode) -> Void

    init(
        initialMode: CompressionMode,
        onCancel: @escaping () -> Void,
        onSave: @escaping (CompressionMode) -> Void
    ) {
        _mode = State(initialValue: initialMode)
        self.onCancel = onCancel
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(DesignSystem.Commands.compression, selection: $mode) {
                    ForEach(CompressionMode.allCases, id: \.self) { option in
                        Text(DesignSystem.Commands.compressionModeName(option)).tag(option)
                    }
                }
                .pickerStyle(.inline)
                Text(DesignSystem.Commands.compressionSaveMessage)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle(DesignSystem.Commands.compressionSaveTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(DesignSystem.Export.cancel, action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(DesignSystem.Commands.compressionSaveConfirm) {
                        onSave(mode)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 280)
        #endif
    }
}

extension View {
    func compressionSavePrompt(reactor: BeaverReactor) -> some View {
        modifier(WorkspaceCompressionSaveModifier(reactor: reactor))
    }
}

private struct WorkspaceCompressionSaveModifier: ViewModifier {
    @ObservedObject var reactor: BeaverReactor

    func body(content: Content) -> some View {
        content
            .sheet(
                isPresented: Binding(
                    get: { reactor.state.compressionPrompt != nil },
                    set: { isPresented in
                        if !isPresented, reactor.state.compressionPrompt != nil {
                            reactor.action(.cancelCompression)
                        }
                    }
                )
            ) {
                CompressionSaveSheet(
                    initialMode: reactor.state.compressionPrompt?.selected ?? CompressionPreference.mode,
                    onCancel: { reactor.action(.cancelCompression) },
                    onSave: { mode in
                        reactor.action(.acceptCompression(mode))
                        reactor.send(.confirmCompression(mode))
                    }
                )
            }
    }
}
