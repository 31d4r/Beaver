#if os(macOS)
import AppKit
import ServiceManagement
import SwiftUI

struct MCPSettingsView: View {
    @State private var status = MCPServiceController().status
    @State private var errorMessage: String?
    @State private var copied = false
    @State private var directories: [MCPAuthorizedDirectoryStore.Record] = []
    private let service = MCPServiceController()
    private let serverURL = "http://127.0.0.1:56632/mcp"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSystem.Spacing.medium) {
                Text("Connect Beaver to compatible AI assistants to work with your PDF documents.")
                    .foregroundStyle(DesignSystem.Colors.supporting)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Toggle(
                        "Enable MCP",
                        isOn: Binding(
                            get: { status == .enabled || status == .requiresApproval },
                            set: { enabled in
                                copied = false
                                if enabled { enable() } else { disable() }
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .disabled(status == .notFound)
                    Spacer()
                    Text(statusText).foregroundStyle(DesignSystem.Colors.supporting)
                }
                Text("Beaver can be closed while MCP is enabled.")
                    .foregroundStyle(DesignSystem.Colors.supporting)
                if status == .requiresApproval {
                    Text("Allow Beaver in System Settings under General > Login Items & Extensions.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Login Items Settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.red).textSelection(.enabled) }
                Divider()
                Button("Copy MCP Configuration") { copyConfiguration() }
                    .buttonStyle(.borderedProminent)
                    .disabled(status != .enabled)
                if copied { Text("Configuration copied.").foregroundStyle(DesignSystem.Colors.supporting) }
                Text(
                    "Copy the configuration and paste it into your MCP client's settings. Keep the configuration private."
                )
                .foregroundStyle(DesignSystem.Colors.supporting)
                .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text("Allowed folders").font(.headline)
                Text("AI assistants can only access folders you select.")
                    .foregroundStyle(DesignSystem.Colors.supporting)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(directories) { directory in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: DesignSystem.Spacing.small) {
                            Text(directory.path).textSelection(.enabled).fixedSize(
                                horizontal: false, vertical: true)
                            Text(directoryStatus(directory.state)).foregroundStyle(DesignSystem.Colors.supporting)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: DesignSystem.Spacing.small)
                        Button("Remove") {
                            perform {
                                try MCPAuthorizedDirectoryStore.shared().remove(directory.id)
                                refreshDirectories()
                            }
                        }
                    }
                }
                Button("Add folder") { addDirectory() }.disabled(status != .enabled)
                Divider()
                DisclosureGroup("Advanced") {
                    VStack(alignment: .leading, spacing: DesignSystem.Spacing.small) {
                        LabeledContent("Server URL", value: serverURL).textSelection(.enabled)
                        Button("Reset connection credentials") {
                            perform {
                                _ = try MCPCredentialStore.shared().rotate()
                                copied = false
                            }
                        }.disabled(status != .enabled)
                        Text("Existing client configurations will stop working after a reset.")
                            .foregroundStyle(DesignSystem.Colors.supporting)
                            .fixedSize(horizontal: false, vertical: true)
                        DisclosureGroup("Available MCP tools") {
                            Text(
                                "beaver_status, list_authorized_directories, list_files, get_pdf_info, merge_pdfs, split_pdf, extract_pages, rotate_pages, reorder_pages, images_to_pdf, pdf_to_images"
                            )
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(.top, DesignSystem.Spacing.small)
                }
            }
            .padding(DesignSystem.Spacing.contentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 500, height: 480)
        .task {
            while !Task.isCancelled {
                refreshDirectories()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onAppear {
            status = service.status
            refreshDirectories()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = service.status
        }
    }

    private var statusText: String {
        switch status {
        case .enabled: String(localized: "mcp.status.enabled", defaultValue: "Enabled (registered)")
        case .notRegistered: String(localized: "mcp.status.disabled", defaultValue: "Disabled")
        case .requiresApproval: String(localized: "mcp.status.approval", defaultValue: "Approval required")
        case .notFound: String(localized: "mcp.status.unavailable", defaultValue: "Unavailable")
        @unknown default: String(localized: "mcp.status.unknown", defaultValue: "Unknown")
        }
    }

    private func directoryStatus(_ state: MCPAuthorizedDirectoryStore.State) -> String {
        switch state {
        case .pending: String(localized: "mcp.directory.pending", defaultValue: "Waiting for agent verification")
        case .ready: String(localized: "mcp.directory.ready", defaultValue: "Authorized")
        case .needsAuthorization:
            String(
                localized: "mcp.directory.denied",
                defaultValue: "Access unavailable. Remove and add this directory again.")
        }
    }

    private func refreshDirectories() {
        do { directories = try MCPAuthorizedDirectoryStore.shared().list() } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform {
            try MCPAuthorizedDirectoryStore.shared().addSelectedDirectory(url)
            refreshDirectories()
        }
    }

    private func enable() {
        perform {
            let credentials = try MCPCredentialStore.shared()
            if try credentials.read() == nil { _ = try credentials.rotate() }
            try service.register()
        }
    }

    private func disable() {
        perform {
            // Revoke first, so requests fail even if service unregistration fails.
            try MCPCredentialStore.shared().revoke()
            try service.unregister()
        }
    }

    private func copyConfiguration() {
        perform {
            guard let token = try MCPCredentialStore.shared().read() else {
                throw MCPCredentialStore.CredentialError.invalidCredential
            }
            let config: [String: Any] = [
                "mcpServers": [
                    "beaver": [
                        "url": serverURL, "headers": ["Authorization": "Bearer \(token)"],
                    ]
                ]
            ]
            let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
            guard let text = String(data: data, encoding: .utf8) else {
                throw MCPCredentialStore.CredentialError.invalidCredential
            }
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(text, forType: .string) else {
                throw MCPCredentialStore.CredentialError.invalidCredential
            }
            copied = true
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
        status = service.status
    }
}
#endif
