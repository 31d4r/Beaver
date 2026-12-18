import Foundation

enum EntropyAnalyzer {
    /// Shannon entropy of a histogram, in bits.
    public static func shannon(_ histogram: [Int]) -> Double {
        let total = histogram.reduce(0, +)
        guard total > 0 else { return 0 }
        var entropy = 0.0
        let t = Double(total)
        for count in histogram where count > 0 {
            let p = Double(count) / t
            entropy -= p * log2(p)
        }
        return entropy
    }

    public static func shannon(of image: LumaImage) -> Double {
        shannon(HistogramAnalyzer.luminance(image))
    }
}
