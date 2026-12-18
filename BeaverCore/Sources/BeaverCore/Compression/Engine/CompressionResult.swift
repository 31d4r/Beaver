import Foundation

public struct CompressionResult: Sendable, Equatable {
    public let originalBytes: Int
    public let compressedBytes: Int
    public let qualityReport: QualityReport?
    public let processingDuration: Duration
    public let usedMRC: Bool
    public let usedFallback: Bool
    public let candidateCount: Int
    public let selectedCodec: String

    public init(
        originalBytes: Int,
        compressedBytes: Int,
        qualityReport: QualityReport?,
        processingDuration: Duration,
        usedMRC: Bool,
        usedFallback: Bool,
        candidateCount: Int,
        selectedCodec: String
    ) {
        self.originalBytes = originalBytes
        self.compressedBytes = compressedBytes
        self.qualityReport = qualityReport
        self.processingDuration = processingDuration
        self.usedMRC = usedMRC
        self.usedFallback = usedFallback
        self.candidateCount = candidateCount
        self.selectedCodec = selectedCodec
    }

    public var savings: Double {
        guard originalBytes > 0 else { return 0 }
        return 1.0 - Double(compressedBytes) / Double(originalBytes)
    }
}
