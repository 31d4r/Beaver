#if os(macOS)
import Foundation
import Testing

struct MCPHTTPRequestTests {
    private func bytes(_ value: String) -> Data { Data(value.utf8) }

    @Test func parsesCompleteAndFragmentedRequests() throws {
        let prefix = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:56632\r\nContent-Length: 2\r\n\r\n"
        #expect(try MCPHTTPRequest.parse(bytes(prefix + "{"))?.method == nil)
        let parsed = try MCPHTTPRequest.parse(bytes(prefix + "{}"))
        let request = try #require(parsed)
        #expect(request.method == "POST")
        #expect(request.path == "/mcp")
        #expect(request.body == bytes("{}"))
    }

    @Test func rejectsAmbiguousFraming() {
        let invalid = [
            "POST /mcp HTTP/1.1\r\nHost: a\r\nHOST: b\r\n\r\n",
            "POST /mcp HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n",
            "POST /mcp HTTP/1.1\r\nHost: a\r\nContent-Length: 0\r\nContent-Length: 2\r\n\r\n{}",
            "POST /mcp HTTP/1.1\r\nHost: a\r\nContent-Length: 1\r\n\r\n{}",
            "POST /other HTTP/1.1\r\nHost: a\r\n\r\n",
            "POST /mcp HTTP/1.1\r\nHost : a\r\n\r\n",
            "POST /mcp HTTP/1.1\r\nHost: a\r\n folded: b\r\n\r\n",
        ]
        for input in invalid {
            #expect(throws: MCPHTTPRequest.ParseError.malformed) { try MCPHTTPRequest.parse(bytes(input)) }
        }
    }

    @Test func rejectsOversizedHeadersAndBodies() {
        #expect(throws: MCPHTTPRequest.ParseError.tooLarge) {
            try MCPHTTPRequest.parse(bytes(String(repeating: "a", count: MCPHTTPRequest.maximumHeaderBytes + 1)))
        }
        #expect(throws: MCPHTTPRequest.ParseError.tooLarge) {
            try MCPHTTPRequest.parse(bytes("POST /mcp HTTP/1.1\r\nHost: a\r\nContent-Length: 1048577\r\n\r\n"))
        }
    }
}
#endif
