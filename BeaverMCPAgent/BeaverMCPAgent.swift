import BeaverCore
import Foundation
import MCP
import os

@main
struct BeaverMCPAgent {
    static func main() async {
        #if DEBUG
        if CommandLine.arguments.contains("--diagnostic-self-test") {
            do {
                try await runDiagnosticSelfTest()
                return
            } catch {
                Logger(subsystem: "com.eldartutnjic.PDFHub.mcp", category: "service")
                    .error("MCP diagnostic self-test failed")
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--http-diagnostic") {
            do {
                guard let token = ProcessInfo.processInfo.environment["BEAVER_MCP_DIAGNOSTIC_TOKEN"] else {
                    throw MCPError.invalidParams("Diagnostic token is missing")
                }
                let listener = try MCPHTTPServer(port: 56632, token: token)
                try await listener.run()
            } catch {
                Logger(subsystem: "com.eldartutnjic.PDFHub.mcp", category: "service")
                    .error("Diagnostic HTTP server failed")
                exit(1)
            }
            return
        }
        #endif
        do {
            let credentials = try MCPCredentialStore.shared()
            guard try credentials.read() != nil else {
                throw MCPError.invalidParams("MCP credential unavailable")
            }
            let directories = try MCPAuthorizedDirectoryStore.shared()
            let handoff = Task {
                while !Task.isCancelled {
                    _ = try? directories.validateForAgent(includeReady: false)
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            defer { handoff.cancel() }
            let listener = try MCPHTTPServer(port: 56632, tokenProvider: { try credentials.read() })
            try await listener.run()
        } catch {
            Logger(subsystem: "com.eldartutnjic.PDFHub.mcp", category: "service")
                .error("MCP server stopped due to a startup or listener error")
            exit(1)
        }
    }

    static func makeServer(gate: MCPRequestGate = MCPRequestGate()) async -> Server {
        let server = Server(name: "Beaver", version: "1.0", capabilities: .init(tools: .init(listChanged: false)))
        await server.withMethodHandler(ListTools.self) { _ in
            .init(
                tools: [
                    Tool(
                        name: "list_authorized_directories",
                        description: "List directories selected by the user and their current access status.",
                        inputSchema: .object(["type": "object", "properties": [:], "additionalProperties": false]),
                        outputSchema: .object([
                            "type": "object", "required": ["directories"], "additionalProperties": false,
                            "properties": [
                                "directories": [
                                    "type": "array",
                                    "items": [
                                        "type": "object", "required": ["directory_id", "path", "status"],
                                        "additionalProperties": false,
                                        "properties": [
                                            "directory_id": ["type": "string"], "path": ["type": "string"],
                                            "status": [
                                                "type": "string", "enum": ["pending", "ready", "needsAuthorization"],
                                            ],
                                        ],
                                    ],
                                ]
                            ],
                        ])
                    ),
                    Tool(
                        name: "beaver_status",
                        description: "Check that the Beaver MCP server responds.",
                        inputSchema: .object(["type": "object", "properties": [:], "additionalProperties": false])
                    ),
                ] + MCPDocumentTools.tools)
        }
        await server.withMethodHandler(CallTool.self) { parameters in
            if MCPDocumentTools.tools.contains(where: { $0.name == parameters.name }) {
                return await MCPDocumentTools.shared.call(parameters, gate: gate)
            }
            guard parameters.arguments?.isEmpty ?? true else {
                throw MCPError.invalidParams("Unexpected arguments")
            }
            if parameters.name == "list_authorized_directories" {
                do {
                    let records = try MCPAuthorizedDirectoryStore.shared().validateForAgent()
                    let values: [Value] = records.map {
                        .object([
                            "directory_id": .string($0.id), "path": .string($0.path),
                            "status": .string($0.state.rawValue),
                        ])
                    }
                    let content = records.map { ["directory_id": $0.id, "path": $0.path, "status": $0.state.rawValue] }
                    let data = try JSONSerialization.data(
                        withJSONObject: ["directories": content], options: [.sortedKeys])
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw MCPError.internalError("Unable to encode directories")
                    }
                    return .init(
                        content: [.text(text: text, annotations: nil, _meta: nil)],
                        structuredContent: .object(["directories": .array(values)]), isError: false)
                } catch {
                    return .init(
                        content: [
                            .text(
                                text: "Unable to read directory permissions. Check Beaver Settings.", annotations: nil,
                                _meta: nil)
                        ], isError: true)
                }
            }
            guard parameters.name == "beaver_status" else { throw MCPError.invalidParams("Unknown tool") }
            return .init(
                content: [.text(text: "Beaver MCP is responding.", annotations: nil, _meta: nil)],
                structuredContent: .object(["status": "ok"]),
                isError: false
            )
        }
        return server
    }

    #if DEBUG
    private static func runDiagnosticSelfTest() async throws {
        let token = String(repeating: "a", count: 64)
        let headers = [("Host", "127.0.0.1:56632"), ("Authorization", "Bearer \(token)")]
        guard MCPHTTPAccess.validate(headers: headers, port: 56632, token: token) == .allowed,
            MCPHTTPAccess.validate(
                headers: headers + [("Origin", "http://127.0.0.1:56632")], port: 56632, token: token) == .allowed,
            MCPHTTPAccess.validate(
                headers: headers + [("Origin", "https://example.com")], port: 56632, token: token) == .forbidden,
            MCPHTTPAccess.validate(headers: headers + [("host", "evil.example")], port: 56632, token: token)
                == .forbidden,
            MCPHTTPAccess.validate(
                headers: headers + [("AUTHORIZATION", "Bearer \(token)")], port: 56632, token: token)
                == .unauthorized,
            MCPHTTPAccess.validate(headers: headers, port: 56632, token: String(repeating: "b", count: 64))
                == .unauthorized,
            MCPHTTPAccess.validate(headers: [("Host", "127.0.0.1:56632")], port: 56632, token: token)
                == .unauthorized
        else {
            throw MCPError.internalError("HTTP access checks failed")
        }
        let server = await makeServer()
        let (clientTransport, serverTransport) = await InMemoryTransport.createConnectedPair()
        let client = Client(name: "Beaver diagnostic", version: "1.0")
        try await server.start(transport: serverTransport)
        _ = try await client.connect(transport: clientTransport)
        let tools = try await client.listTools().tools
        guard
            Set(tools.map(\.name))
                == Set(["beaver_status", "list_authorized_directories"] + MCPDocumentTools.tools.map(\.name))
        else {
            throw MCPError.internalError("Diagnostic tool was not advertised")
        }
        let result: (content: [Tool.Content], isError: Bool?) = try await client.callTool(name: "beaver_status")
        guard result.isError != true, !result.content.isEmpty else {
            throw MCPError.internalError("Diagnostic tool did not respond")
        }
        await client.disconnect()
        await server.stop()
    }
    #endif
}
