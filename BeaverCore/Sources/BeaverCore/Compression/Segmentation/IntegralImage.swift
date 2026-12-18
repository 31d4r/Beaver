import Foundation

public struct IntegralImage: Sendable {
    public let width: Int
    public let height: Int
    /// Inclusive prefix sums, size (height+1)*(width+1).
    public let sum: [Int64]
    public let sumSq: [Int64]

    public init(luma: LumaImage) {
        width = luma.width
        height = luma.height
        let w = width + 1
        let h = height + 1
        var s = [Int64](repeating: 0, count: w * h)
        var q = [Int64](repeating: 0, count: w * h)
        for y in 0..<height {
            var row = Int64(0)
            var rowSq = Int64(0)
            for x in 0..<width {
                let v = Int64(luma.pixels[y * width + x])
                row += v
                rowSq += v * v
                let idx = (y + 1) * w + (x + 1)
                s[idx] = s[y * w + (x + 1)] + row
                q[idx] = q[y * w + (x + 1)] + rowSq
            }
        }
        sum = s
        sumSq = q
    }

    public func areaSum(x0: Int, y0: Int, x1: Int, y1: Int) -> Int64 {
        let l = max(0, min(width, x0))
        let t = max(0, min(height, y0))
        let r = max(l, min(width, x1))
        let b = max(t, min(height, y1))
        let w = width + 1
        return sum[b * w + r] - sum[t * w + r] - sum[b * w + l] + sum[t * w + l]
    }

    public func areaSumSq(x0: Int, y0: Int, x1: Int, y1: Int) -> Int64 {
        let l = max(0, min(width, x0))
        let t = max(0, min(height, y0))
        let r = max(l, min(width, x1))
        let b = max(t, min(height, y1))
        let w = width + 1
        return sumSq[b * w + r] - sumSq[t * w + r] - sumSq[b * w + l] + sumSq[t * w + l]
    }
}
