#if os(macOS)
import Foundation

/// Validates raw HTTP header fields before they reach an MCP transport.
enum MCPHTTPAccess {
    enum Decision: Equatable {
        case allowed
        case forbidden
        case unauthorized
    }

    static func validate(
        headers: [(String, String)], port: UInt16, tokenProvider: () throws -> String?
    ) -> Decision {
        guard let token = try? tokenProvider() else { return .unauthorized }
        return validate(headers: headers, port: port, token: token)
    }

    static func validate(headers: [(String, String)], port: UInt16, token: String) -> Decision {
        let expectedHost = "127.0.0.1:\(port)"
        let hosts = values(for: "host", in: headers)
        guard hosts.count == 1, hosts[0] == expectedHost else { return .forbidden }

        let origins = values(for: "origin", in: headers)
        guard origins.isEmpty || (origins.count == 1 && origins[0] == "http://\(expectedHost)") else {
            return .forbidden
        }

        let credentials = values(for: "authorization", in: headers)
        guard credentials.count == 1, credentials[0].hasPrefix("Bearer ") else { return .unauthorized }
        let expected = Array(token.utf8)
        let supplied = Array(credentials[0].dropFirst(7).utf8)
        guard expected.count == 64,
            expected.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
            supplied.count == expected.count
        else { return .unauthorized }
        let difference = zip(supplied, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) }
        return difference == 0 ? .allowed : .unauthorized
    }

    private static func values(for name: String, in headers: [(String, String)]) -> [String] {
        headers.compactMap { $0.0.lowercased() == name ? $0.1 : nil }
    }
}
#endif
