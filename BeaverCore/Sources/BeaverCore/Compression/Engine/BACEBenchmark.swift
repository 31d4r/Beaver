import CoreGraphics
import Foundation

/// Records measured compression outcomes. Callers must fill values from real runs.
struct BACEBenchmarkRecord: Sendable, Equatable {
    var category: String
    var referenceBytes: Int
    var exportedBytes: Int
    var duration: Duration
    var globalSSIM: Double?
    var edgeSimilarity: Double?
    var characterErrorRate: Double?
    var candidateCount: Int
    var codec: String
    var usedMRC: Bool
    var usedFallback: Bool

    var ratio: Double {
        guard referenceBytes > 0 else { return 0 }
        return Double(exportedBytes) / Double(referenceBytes)
    }

    init(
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

enum BACEBenchmark {
    static func measure(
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
