import Foundation

struct SauvolaConfiguration: Sendable, Equatable {
    var windowSize: Int
    var k: Double
    var dynamicRange: Double

    init(windowSize: Int = 31, k: Double = 0.2, dynamicRange: Double = 128) {
        self.windowSize = max(3, windowSize | 1)
        self.k = k
        self.dynamicRange = max(1, dynamicRange)
    }
}

struct BinaryMask: Sendable, Equatable {
    let width: Int
    let height: Int
    /// 1 = foreground, 0 = background.
    var pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    func inverted() -> BinaryMask {
        BinaryMask(width: width, height: height, pixels: pixels.map { $0 == 0 ? 1 : 0 })
    }
}

enum SauvolaThreshold {
    static func binarize(
        _ luma: LumaImage,
        configuration: SauvolaConfiguration = SauvolaConfiguration()
    ) -> BinaryMask {
        let integral = IntegralImage(luma: luma)
        let half = configuration.windowSize / 2
        var out = [UInt8](repeating: 0, count: luma.count)
        let meanLuma = luma.pixels.reduce(0) { $0 + Int($1) } / max(luma.count, 1)
        let invert = meanLuma < 110

        for y in 0..<luma.height {
            for x in 0..<luma.width {
                let x0 = x - half
                let y0 = y - half
                let x1 = x + half + 1
                let y1 = y + half + 1
                let l = max(0, x0)
                let t = max(0, y0)
                let r = min(luma.width, x1)
                let b = min(luma.height, y1)
                let n = Double(max(1, (r - l) * (b - t)))
                let sum = Double(integral.areaSum(x0: l, y0: t, x1: r, y1: b))
                let sumSq = Double(integral.areaSumSq(x0: l, y0: t, x1: r, y1: b))
                let mean = sum / n
                let variance = max(0, sumSq / n - mean * mean)
                let std = sqrt(variance)
                let threshold = mean * (1 + configuration.k * (std / configuration.dynamicRange - 1))
                let dark = Double(luma[x, y]) < threshold
                out[y * luma.width + x] = (invert ? !dark : dark) ? 1 : 0
            }
        }
        return BinaryMask(width: luma.width, height: luma.height, pixels: out)
    }
}
