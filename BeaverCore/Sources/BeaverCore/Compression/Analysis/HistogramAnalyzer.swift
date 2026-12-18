import Foundation

enum HistogramAnalyzer {
    public static func luminance(_ image: LumaImage) -> [Int] {
        var bins = [Int](repeating: 0, count: 256)
        for value in image.pixels {
            bins[Int(value)] += 1
        }
        return bins
    }

    public static func occupancy(_ histogram: [Int]) -> Int {
        histogram.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
    }
}
