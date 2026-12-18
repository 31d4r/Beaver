import Foundation

struct CompressionCandidate: Sendable {
    var data: Data
    var codec: String
    var jpegQuality: Double?
    var backgroundDPI: Double?
    var usedMRC: Bool
    var report: QualityReport?
}
