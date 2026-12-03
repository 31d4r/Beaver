#if os(macOS)
import ServiceManagement

/// Controls the embedded agent. Registration must only follow explicit user consent.
@MainActor
struct MCPServiceController {
    private let service = SMAppService.agent(plistName: "com.eldartutnjic.PDFHub.mcp.plist")

    var status: SMAppService.Status { service.status }

    func register() throws {
        try service.register()
    }

    func unregister() throws {
        try service.unregister()
    }
}
#endif
