#if os(macOS)
import Foundation
import MCP
import Network
import os

/// Cancellation can be signaled from the listener queue while a tool is processing.
final class MCPRequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() { lock.withLock { cancelled = true } }
    func check() throws {
        if Task.isCancelled || lock.withLock({ cancelled }) { throw CancellationError() }
    }
}

/// Loopback-only MCP listener. Each request owns its SDK server and
/// transport so concurrent clients cannot collide on JSON-RPC request IDs.
final class MCPHTTPServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.eldartutnjic.PDFHub.mcp.http")
    private let listener: NWListener
    private let port: UInt16
    private let tokenProvider: @Sendable () throws -> String?
    private var connections: [UUID: NWConnection] = [:]  // Access only on queue.
    private var gates: [UUID: MCPRequestGate] = [:]  // Access only on queue.
    private var processing: Set<UUID> = []  // Access only on queue.
    private var finished = false  // Access only on queue.

    convenience init(port: UInt16, token: String) throws {
        guard
            MCPHTTPAccess.validate(
                headers: [("Host", "127.0.0.1:\(port)"), ("Authorization", "Bearer \(token)")], port: port,
                token: token) == .allowed,
            NWEndpoint.Port(rawValue: port) != nil, port != 0
        else {
            throw MCPError.invalidParams("A valid port and a 64-character hexadecimal token are required")
        }
        try self.init(port: port, tokenProvider: { token })
    }

    init(port: UInt16, tokenProvider: @escaping @Sendable () throws -> String?) throws {
        guard let endpointPort = NWEndpoint.Port(rawValue: port), port != 0 else {
            throw MCPError.invalidParams("A valid port is required")
        }
        self.port = port
        self.tokenProvider = tokenProvider
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: endpointPort)
        parameters.requiredInterfaceType = .loopback
        self.listener = try NWListener(using: parameters)
    }

    func run() async throws {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: queue)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: queue)
        terminate.setEventHandler { [listener] in listener.cancel() }
        interrupt.setEventHandler { [listener] in listener.cancel() }
        terminate.resume()
        interrupt.resume()
        defer {
            terminate.cancel()
            interrupt.cancel()
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, !self.finished else { return }
                switch state {
                case .ready:
                    Logger(subsystem: "com.eldartutnjic.PDFHub.mcp", category: "http").notice(
                        "MCP listener ready on loopback")
                case .failed(let error):
                    self.finished = true
                    self.closeConnections()
                    continuation.resume(throwing: error)
                case .cancelled:
                    self.finished = true
                    self.closeConnections()
                    continuation.resume()
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < 32 else {
            connection.cancel()
            return
        }
        let id = UUID()
        connections[id] = connection
        gates[id] = MCPRequestGate()
        connection.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.close(id) }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, !self.processing.contains(id) else { return }
            self.close(id)
        }
        receive(connection, id: id, data: Data())
    }

    private func close(_ id: UUID) {
        gates.removeValue(forKey: id)?.cancel()
        processing.remove(id)
        connections.removeValue(forKey: id)?.cancel()
    }

    private func closeConnections() {
        for gate in gates.values { gate.cancel() }
        gates.removeAll()
        processing.removeAll()
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
    }

    private func receive(_ connection: NWConnection, id: UUID, data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
            [weak self] bytes, _, complete, error in
            guard let self, self.connections[id] != nil else { return }
            var accumulated = data
            if let bytes { accumulated.append(bytes) }
            do {
                if let request = try MCPHTTPRequest.parse(accumulated), let gate = self.gates[id] {
                    self.processing.insert(id)
                    self.queue.asyncAfter(deadline: .now() + 120) { [weak self] in self?.close(id) }
                    Task {
                        let response = await self.handle(request, gate: gate)
                        self.queue.async { self.send(response, to: connection, id: id) }
                    }
                } else if error != nil || complete {
                    self.close(id)
                } else {
                    self.receive(connection, id: id, data: accumulated)
                }
            } catch {
                self.send(.error(statusCode: 400, .invalidRequest("Invalid HTTP request")), to: connection, id: id)
            }
        }
    }

    private func handle(_ request: MCPHTTPRequest, gate: MCPRequestGate) async -> HTTPResponse {
        switch MCPHTTPAccess.validate(headers: request.headers, port: port, tokenProvider: tokenProvider) {
        case .forbidden:
            return .error(statusCode: 403, .invalidRequest("Forbidden"))
        case .unauthorized:
            return .error(
                statusCode: 401, .invalidRequest("Authentication required"),
                extraHeaders: ["WWW-Authenticate": "Bearer"])
        case .allowed: break
        }
        let server = await BeaverMCPAgent.makeServer(gate: gate)
        let transport = StatelessHTTPServerTransport()
        do {
            try await server.start(transport: transport)
        } catch {
            return .error(statusCode: 500, .internalError("Unable to start transport"))
        }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(110))
            if !Task.isCancelled {
                gate.cancel()
                await server.stop()
            }
        }
        let headers = Dictionary(uniqueKeysWithValues: request.headers)
        let response = await transport.handleRequest(
            HTTPRequest(method: request.method, headers: headers, body: request.body, path: request.path))
        timeout.cancel()
        await server.stop()
        return response
    }

    private func send(_ response: HTTPResponse, to connection: NWConnection, id: UUID) {
        guard connections[id] != nil else { return }
        let body = response.bodyData ?? Data()
        let reason: String =
            switch response.statusCode {
            case 200: "OK"
            case 202: "Accepted"
            case 400: "Bad Request"
            case 401: "Unauthorized"
            case 403: "Forbidden"
            case 404: "Not Found"
            case 405: "Method Not Allowed"
            case 406: "Not Acceptable"
            case 415: "Unsupported Media Type"
            default: "Internal Server Error"
            }
        var head =
            "HTTP/1.1 \(response.statusCode) \(reason)\r\nConnection: close\r\nContent-Length: \(body.count)\r\n"
        for (name, value) in response.headers
        where name.lowercased() != "connection" && name.lowercased() != "content-length" {
            head += "\(name): \(value)\r\n"
        }
        head += "\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(
            content: payload,
            completion: .contentProcessed { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.close(id) }
            })
    }
}
#endif
