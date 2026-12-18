import Foundation

struct CandidateCache: Sendable {
    private var items: [String: Data] = [:]

    mutating func data(for key: String, encode: () -> Data?) -> Data? {
        if let existing = items[key] { return existing }
        guard let encoded = encode() else { return nil }
        items[key] = encoded
        return encoded
    }
}
