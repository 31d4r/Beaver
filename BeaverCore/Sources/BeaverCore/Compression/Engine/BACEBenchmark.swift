import CoreGraphics
import Foundation

/// Records measured compression outcomes. Callers must fill values from real runs.
public struct BACEBenchmarkRecord: Sendable, Equatable {
    public var category: String
    public var referenceBytes: Int
    public var exportedBytes: Int
    public var duration: Duration
    public var globalSSIM: Double?
    public var edgeSimilarity: Double?
    public var characterErrorRate: Double?
    public var candidateCount: Int
    public var codec: String
    public var usedMRC: Bool
    public var usedFallback: Bool

    public var ratio: Double {
        guard referenceBytes > 0 else { return 0 }
        return Double(exportedBytes) / Double(referenceBytes)
    }

    public init(
        category: String,
        referenceBytes: Int,
        exportedBytes: Int,
        duration: Duration,
        globalSSIM: Double?,
        edgeSimilarity: Double?,
        characterErrorRate: Double?,
        candidateCount: Int,
        codec: String,
        usedMRC: Bool,
        usedFallback: Bool
    ) {
        self.category = category
        self.referenceBytes = referenceBytes
        self.exportedBytes = exportedBytes
        self.duration = duration
        self.globalSSIM = globalSSIM
        self.edgeSimilarity = edgeSimilarity
        self.characterErrorRate = characterErrorRate
        self.candidateCount = candidateCount
        self.codec = codec
        self.usedMRC = usedMRC
        self.usedFallback = usedFallback
    }
}

public enum BACEBenchmark {
    public static func measure(
        category: String,
        image: CGImage,
        format: PageExportFormat,
        mode: CompressionMode
    ) async throws -> BACEBenchmarkRecord {
        let (data, result) = try await BACEEngine().compressImage(image, format: format, mode: mode)
        return BACEBenchmarkRecord(
            category: category,
            referenceBytes: result.originalBytes,
            exportedBytes: data.count,
            duration: result.processingDuration,
            globalSSIM: result.qualityReport?.globalSSIM,
            edgeSimilarity: result.qualityReport?.edgeSimilarity,
            characterErrorRate: result.qualityReport?.characterErrorRate,
            candidateCount: result.candidateCount,
            codec: result.selectedCodec,
            usedMRC: result.usedMRC,
            usedFallback: result.usedFallback
        )
    }
}
