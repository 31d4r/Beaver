import CoreGraphics
import Foundation

/// Cosine similarity of Sobel gradient magnitudes. Sensitive to blur, edge shift, and thin-line loss.
public enum EdgeSimilarity {
    public static func score(reference: CGImage, distorted: CGImage) -> Double? {
        score(reference: reference, distorted: distorted, maxSide: nil)
    }

    public static func score(reference: CGImage, distorted: CGImage, maxSide: Int?) -> Double? {
        guard let a = LumaImage.make(from: reference, maxSide: maxSide),
            let b = LumaImage.make(from: distorted, maxSide: maxSide)
        else { return nil }
        return score(reference: a, distorted: b)
    }

    static func score(reference: LumaImage, distorted: LumaImage) -> Double? {
        guard reference.width == distorted.width, reference.height == distorted.height else { return nil }
        let magA = EdgeAnalyzer.sobelMagnitude(reference)
        let magB = EdgeAnalyzer.sobelMagnitude(distorted)
        var dot = 0.0
        var na = 0.0
        var nb = 0.0
        for i in 0..<magA.count {
            let x = Double(magA[i])
            let y = Double(magB[i])
            dot += x * y
            na += x * x
            nb += y * y
        }
        let denom = sqrt(na) * sqrt(nb)
        guard denom > 0 else { return 1 }
        return min(1, max(0, dot / denom))
    }
}
