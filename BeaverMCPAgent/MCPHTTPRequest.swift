#if os(macOS)
import Foundation

/// A deliberately narrow HTTP/1.1 request parser. Connections carry one request
/// and are closed after the response, so ambiguous framing is never forwarded.
struct MCPHTTPRequest {
    enum ParseError: Error, Equatable {
        case malformed
        case tooLarge
    }

    static let maximumHeaderBytes = 16_384
    static let maximumBodyBytes = 1_048_576

    let method: String
    let path: String
    let headers: [(String, String)]
    let body: Data

    /// Returns nil for an incomplete request and throws for invalid framing.
    static func parse(_ data: Data) throws -> MCPHTTPRequest? {
        let separator = Data([13, 10, 13, 10])
        guard let boundary = data.range(of: separator) else {
            if data.count > maximumHeaderBytes { throw ParseError.tooLarge }
            return nil
        }
        guard boundary.lowerBound <= maximumHeaderBytes else { throw ParseError.tooLarge }
        let headerData = data.prefix(boundary.lowerBound)
        guard headerData.allSatisfy({ $0 == 9 || $0 == 10 || $0 == 13 || (32...126).contains($0) }),
            let head = String(data: headerData, encoding: .ascii)
        else { throw ParseError.malformed }
        let lines = head.components(separatedBy: "\r\n")
        guard let first = lines.first else { throw ParseError.malformed }
        let requestLine = first.split(separator: " ", omittingEmptySubsequences: false)
        guard requestLine.count == 3, requestLine[2] == "HTTP/1.1",
            ["POST", "GET", "DELETE"].contains(String(requestLine[0])), requestLine[1] == "/mcp"
        else {
            throw ParseError.malformed
        }

        var headers: [(String, String)] = []
        var names = Set<String>()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw ParseError.malformed }
            let name = String(line[..<colon])
            guard !name.isEmpty,
                name.utf8.allSatisfy({ byte in
                    (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
                        || "!#$%&'*+-.^_`|~".utf8.contains(byte)
                }), names.insert(name.lowercased()).inserted
            else { throw ParseError.malformed }
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !value.utf8.contains(where: { $0 < 32 && $0 != 9 }) else { throw ParseError.malformed }
            headers.append((name, value))
        }
        guard !names.contains("transfer-encoding") else { throw ParseError.malformed }
        let lengths = headers.filter { $0.0.lowercased() == "content-length" }.map(\.1)
        let length: Int
        if let value = lengths.first {
            guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
                let parsed = Int(value)
            else { throw ParseError.malformed }
            length = parsed
        } else {
            length = 0
        }
        guard length <= maximumBodyBytes else { throw ParseError.tooLarge }
        let bodyStart = boundary.upperBound
        guard data.count >= bodyStart + length else { return nil }
        guard data.count == bodyStart + length else { throw ParseError.malformed }
        return MCPHTTPRequest(
            method: String(requestLine[0]), path: String(requestLine[1]), headers: headers,
            body: data.subdata(in: bodyStart..<data.count))
    }
}
#endif
