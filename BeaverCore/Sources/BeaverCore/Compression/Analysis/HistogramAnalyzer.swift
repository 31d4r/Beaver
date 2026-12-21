import Foundation

enum HistogramAnalyzer {
    static func luminance(_ image: LumaImage) -> [Int] {
        var bins = [Int](repeating: 0, count: 256)
        for value in image.pixels {
            bins[Int(value)] += 1
        }
        return bins
    }

    static func occupancy(_ histogram: [Int]) -> Int {
        histogram.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
    }
}
