import Foundation

/// Centralized quality thresholds. Values are experimental starting points, not calibrated optima.
public struct CompressionPolicy: Sendable, Equatable {
    public var minGlobalSSIM: Double
    public var minTextSSIM: Double
    public var minEdgeSimilarity: Double
    public var maxCharacterErrorRate: Double
    public var allowMRC: Bool
    public var allowDownsampling: Bool
    public var allowLossyJPEG: Bool
    public var jpegQualities: [Double]
    public var backgroundDPICandidates: [Double]
    public var maxCandidates: Int
    public var requirePixelEquality: Bool
    /// When OCR cannot run on a text-like page, reject the candidate instead of treating it as safe.
    public var rejectWhenOCRUnavailableOnText: Bool
    /// Longest side used for SSIM, edge, and regional checks. Encoding stays at full resolution.
    public var validationMaxSide: Int

    public init(
        minGlobalSSIM: Double,
        minTextSSIM: Double,
        minEdgeSimilarity: Double,
        maxCharacterErrorRate: Double,
        allowMRC: Bool,
        allowDownsampling: Bool,
        allowLossyJPEG: Bool,
        jpegQualities: [Double],
        backgroundDPICandidates: [Double],
        maxCandidates: Int,
        requirePixelEquality: Bool,
        rejectWhenOCRUnavailableOnText: Bool,
        validationMaxSide: Int = 1024
    ) {
        self.minGlobalSSIM = minGlobalSSIM
        self.minTextSSIM = minTextSSIM
        self.minEdgeSimilarity = minEdgeSimilarity
        self.maxCharacterErrorRate = maxCharacterErrorRate
        self.allowMRC = allowMRC
        self.allowDownsampling = allowDownsampling
        self.allowLossyJPEG = allowLossyJPEG
        self.jpegQualities = jpegQualities
        self.backgroundDPICandidates = backgroundDPICandidates
        self.maxCandidates = maxCandidates
        self.requirePixelEquality = requirePixelEquality
        self.rejectWhenOCRUnavailableOnText = rejectWhenOCRUnavailableOnText
        self.validationMaxSide = validationMaxSide
    }

    public static let lossless = CompressionPolicy(
        minGlobalSSIM: 1.0,
        minTextSSIM: 1.0,
        minEdgeSimilarity: 1.0,
        maxCharacterErrorRate: 0.0,
        allowMRC: false,
        allowDownsampling: false,
        allowLossyJPEG: false,
        jpegQualities: [1.0],
        backgroundDPICandidates: [],
        maxCandidates: 2,
        requirePixelEquality: true,
        rejectWhenOCRUnavailableOnText: false,
        validationMaxSide: 1024
    )

    public static let adaptive = CompressionPolicy(
        minGlobalSSIM: 0.97,
        minTextSSIM: 0.98,
        minEdgeSimilarity: 0.95,
        maxCharacterErrorRate: 0.0,
        allowMRC: true,
        allowDownsampling: true,
        allowLossyJPEG: true,
        jpegQualities: [0.40, 0.55, 0.70, 0.85, 0.95],
        backgroundDPICandidates: [100, 150, 200],
        maxCandidates: 12,
        requirePixelEquality: false,
        rejectWhenOCRUnavailableOnText: true,
        validationMaxSide: 1024
    )

    public static let maximum = CompressionPolicy(
        minGlobalSSIM: 0.93,
        minTextSSIM: 0.96,
        minEdgeSimilarity: 0.90,
        maxCharacterErrorRate: 0.02,
        allowMRC: true,
        allowDownsampling: true,
        allowLossyJPEG: true,
        jpegQualities: [0.35, 0.50, 0.65, 0.80, 0.90],
        backgroundDPICandidates: [100, 150, 200],
        maxCandidates: 12,
        requirePixelEquality: false,
        rejectWhenOCRUnavailableOnText: true,
        validationMaxSide: 1024
    )

    public static func policy(for mode: CompressionMode) -> CompressionPolicy {
        switch mode {
        case .lossless: return .lossless
        case .adaptive: return .adaptive
        case .maximum: return .maximum
        }
    }
}
