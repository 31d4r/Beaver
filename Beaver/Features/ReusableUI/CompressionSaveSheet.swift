import BeaverCore
import SwiftUI

/// Asks which compression to use before Convert, Scan, or Compress PDF writes a file.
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
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    /// A compact sheet: radio buttons, the explanation, then Cancel and Save. A Form would put
    /// the picker label in a leading column that draws outside the sheet.
    private var macBody: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.medium) {
            Text(DesignSystem.Commands.compressionSaveTitle)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Picker(DesignSystem.Commands.compression, selection: $mode) {
                ForEach(CompressionMode.allCases, id: \.self) { option in
                    Text(DesignSystem.Commands.compressionModeName(option)).tag(option)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Text(DesignSystem.Commands.compressionSaveMessage)
                .foregroundStyle(DesignSystem.Colors.supporting)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DesignSystem.Spacing.small) {
                Spacer()
                Button(DesignSystem.Export.cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(DesignSystem.Commands.compressionSaveConfirm) {
                    onSave(mode)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(DesignSystem.Spacing.large)
        .frame(width: Constants.macWidth)
    }
    #else
    private var iosBody: some View {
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
            .navigationBarTitleDisplayMode(.inline)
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
    }
    #endif
}

#if os(macOS)
private enum Constants {
    static let macWidth: CGFloat = 360
}
#endif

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
