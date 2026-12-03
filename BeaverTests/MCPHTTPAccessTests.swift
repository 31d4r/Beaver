#if os(macOS)
import Testing

struct MCPHTTPAccessTests {
    private let token = String(repeating: "a", count: 64)
    private let port: UInt16 = 56632

    private var validHeaders: [(String, String)] {
        [("Host", "127.0.0.1:56632"), ("Authorization", "Bearer \(token)")]
    }

    @Test func acceptsAuthenticatedLoopbackRequests() {
        #expect(MCPHTTPAccess.validate(headers: validHeaders, port: port, token: token) == .allowed)
        #expect(
            MCPHTTPAccess.validate(
                headers: validHeaders + [("Origin", "http://127.0.0.1:56632")], port: port, token: token)
                == .allowed)
    }

    @Test func rejectsUntrustedHostsAndOrigins() {
        #expect(
            MCPHTTPAccess.validate(
                headers: [("Host", "evil.example"), ("Authorization", "Bearer \(token)")], port: port, token: token)
                == .forbidden)
        #expect(
            MCPHTTPAccess.validate(headers: validHeaders + [("HOST", "127.0.0.1:56632")], port: port, token: token)
                == .forbidden)
        #expect(
            MCPHTTPAccess.validate(
                headers: validHeaders + [("Origin", "https://evil.example")], port: port, token: token)
                == .forbidden)
        #expect(
            MCPHTTPAccess.validate(
                headers: validHeaders + [
                    ("Origin", "http://127.0.0.1:56632"), ("origin", "http://127.0.0.1:56632"),
                ], port: port, token: token) == .forbidden)
    }

    @Test func usesCurrentCredentialAndFailsClosed() {
        enum StoreFailure: Error { case unavailable }
        var current: String? = token
        #expect(MCPHTTPAccess.validate(headers: validHeaders, port: port, tokenProvider: { current }) == .allowed)
        current = String(repeating: "b", count: 64)
        #expect(
            MCPHTTPAccess.validate(headers: validHeaders, port: port, tokenProvider: { current }) == .unauthorized)
        current = nil
        #expect(
            MCPHTTPAccess.validate(headers: validHeaders, port: port, tokenProvider: { current }) == .unauthorized)
        #expect(
            MCPHTTPAccess.validate(
                headers: validHeaders, port: port, tokenProvider: { throw StoreFailure.unavailable })
                == .unauthorized)
    }

    @Test func rejectsMissingIncorrectAndDuplicateCredentials() {
        #expect(
            MCPHTTPAccess.validate(headers: [("Host", "127.0.0.1:56632")], port: port, token: token)
                == .unauthorized)
        #expect(
            MCPHTTPAccess.validate(headers: validHeaders, port: port, token: String(repeating: "b", count: 64))
                == .unauthorized)
        #expect(
            MCPHTTPAccess.validate(
                headers: validHeaders + [("authorization", "Bearer \(token)")], port: port, token: token)
                == .unauthorized)
        #expect(MCPHTTPAccess.validate(headers: validHeaders, port: port, token: "weak") == .unauthorized)
    }
}
#endif
