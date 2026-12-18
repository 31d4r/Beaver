import Foundation

public enum QualityGateOutcome: Sendable, Equatable {
    case passed
    case failed
    case unavailable
    case unreliable
    case unsupported
}

public struct QualityReport: Sendable, Equatable {
    public let globalSSIM: Double
    public let textRegionSSIM: Double?
    public let edgeSimilarity: Double
    public let characterErrorRate: Double?
    public let protectedRegionsValid: Bool
    public let structuralIntegrityValid: Bool
    public let outcome: QualityGateOutcome
    public let pixelsEqual: Bool

    public init(
        globalSSIM: Double,
        textRegionSSIM: Double?,
        edgeSimilarity: Double,
        characterErrorRate: Double?,
        protectedRegionsValid: Bool,
        structuralIntegrityValid: Bool,
        outcome: QualityGateOutcome,
        pixelsEqual: Bool
    ) {
        self.globalSSIM = globalSSIM
        self.textRegionSSIM = textRegionSSIM
        self.edgeSimilarity = edgeSimilarity
        self.characterErrorRate = characterErrorRate
        self.protectedRegionsValid = protectedRegionsValid
        self.structuralIntegrityValid = structuralIntegrityValid
        self.outcome = outcome
        self.pixelsEqual = pixelsEqual
    }
}

public enum QualityGate {
    /// Every applicable constraint must pass. Unknown OCR on text-like pages is not success.
    public static func evaluate(
        report: inout QualityReport,
        policy: CompressionPolicy,
        isTextLike: Bool,
        ocrStatus: QualityGateOutcome
    ) -> QualityGateOutcome {
        if policy.requirePixelEquality {
            let outcome: QualityGateOutcome = report.pixelsEqual ? .passed : .failed
            report = replacingOutcome(report, outcome)
            return outcome
        }

        if ocrStatus == .unavailable || ocrStatus == .unreliable || ocrStatus == .unsupported {
            if isTextLike && policy.rejectWhenOCRUnavailableOnText {
                report = replacingOutcome(report, ocrStatus)
                return ocrStatus
            }
        }

        if ocrStatus == .failed {
            report = replacingOutcome(report, .failed)
            return .failed
        }

        guard report.structuralIntegrityValid, report.protectedRegionsValid else {
            report = replacingOutcome(report, .failed)
            return .failed
        }
        guard report.globalSSIM >= policy.minGlobalSSIM else {
            report = replacingOutcome(report, .failed)
            return .failed
        }
        if isTextLike, let textSSIM = report.textRegionSSIM, textSSIM < policy.minTextSSIM {
            report = replacingOutcome(report, .failed)
            return .failed
        }
        guard report.edgeSimilarity >= policy.minEdgeSimilarity else {
            report = replacingOutcome(report, .failed)
            return .failed
        }
        if isTextLike, let cer = report.characterErrorRate, cer > policy.maxCharacterErrorRate {
            report = replacingOutcome(report, .failed)
            return .failed
        }
        report = replacingOutcome(report, .passed)
        return .passed
    }

    private static func replacingOutcome(_ report: QualityReport, _ outcome: QualityGateOutcome) -> QualityReport {
        QualityReport(
            globalSSIM: report.globalSSIM,
            textRegionSSIM: report.textRegionSSIM,
            edgeSimilarity: report.edgeSimilarity,
            characterErrorRate: report.characterErrorRate,
            protectedRegionsValid: report.protectedRegionsValid,
            structuralIntegrityValid: report.structuralIntegrityValid,
            outcome: outcome,
            pixelsEqual: report.pixelsEqual
        )
    }
}
