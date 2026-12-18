import Foundation

/// User-facing compression policy for image and scan PDF exports.
public enum CompressionMode: String, Sendable, CaseIterable, Hashable {
    /// Encoding and structure only. No lossy JPEG search, downsampling, or MRC.
    case lossless
    /// Default. Classify content and pick the smallest candidate that passes the quality gate.
    case adaptive
    /// Prefer smaller files with still-mandatory readability constraints.
    case maximum

    public var displayName: String {
        switch self {
        case .lossless: return "Lossless"
        case .adaptive: return "Smart Compression"
        case .maximum: return "Maximum Compression"
        }
    }
}
