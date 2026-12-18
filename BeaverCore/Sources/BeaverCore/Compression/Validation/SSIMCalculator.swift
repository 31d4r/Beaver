import CoreGraphics
import Foundation

/// Structural Similarity Index on Rec.709-style luma in sRGB-drawn DeviceGray, 8-bit, L = 255.
/// Uses 8×8 windows with a uniform kernel (Wang et al., SSIM).
public enum SSIMCalculator {
    public static let windowSize = 8
    public static let k1 = 0.01
    public static let k2 = 0.03
    public static let dynamicRange = 255.0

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
        let w = reference.width
        let h = reference.height
        let size = windowSize
        guard w >= size, h >= size else {
            return pixelSSIM(reference.pixels, distorted.pixels)
        }

        let c1 = (k1 * dynamicRange) * (k1 * dynamicRange)
        let c2 = (k2 * dynamicRange) * (k2 * dynamicRange)
        let n = Double(size * size)
        var sum = 0.0
        var windows = 0
        let step = max(1, size / 2)

        for y in stride(from: 0, through: h - size, by: step) {
            for x in stride(from: 0, through: w - size, by: step) {
                var meanX = 0.0
                var meanY = 0.0
                for dy in 0..<size {
                    let row = (y + dy) * w + x
                    for dx in 0..<size {
                        meanX += Double(reference.pixels[row + dx])
                        meanY += Double(distorted.pixels[row + dx])
                    }
                }
                meanX /= n
                meanY /= n
                var varX = 0.0
                var varY = 0.0
                var cov = 0.0
                for dy in 0..<size {
                    let row = (y + dy) * w + x
                    for dx in 0..<size {
                        let xv = Double(reference.pixels[row + dx]) - meanX
                        let yv = Double(distorted.pixels[row + dx]) - meanY
                        varX += xv * xv
                        varY += yv * yv
                        cov += xv * yv
                    }
                }
                varX /= (n - 1)
                varY /= (n - 1)
                cov /= (n - 1)
                let num = (2 * meanX * meanY + c1) * (2 * cov + c2)
                let den = (meanX * meanX + meanY * meanY + c1) * (varX + varY + c2)
                if den > 0 {
                    sum += num / den
                    windows += 1
                }
            }
        }
        guard windows > 0 else { return nil }
        return min(1, max(0, sum / Double(windows)))
    }

    public static func regionalScore(
        reference: CGImage,
        distorted: CGImage,
        regions: [CGRect]
    ) -> Double? {
        regionalScore(reference: reference, distorted: distorted, regions: regions, maxSide: nil)
    }

    public static func regionalScore(
        reference: CGImage,
        distorted: CGImage,
        regions: [CGRect],
        maxSide: Int?
    ) -> Double? {
        guard let a = LumaImage.make(from: reference, maxSide: maxSide),
            let b = LumaImage.make(from: distorted, maxSide: maxSide)
        else { return nil }
        return regionalScore(reference: a, distorted: b, regions: regions)
    }

    static func regionalScore(
        reference a: LumaImage,
        distorted b: LumaImage,
        regions: [CGRect]
    ) -> Double? {
        guard a.width == b.width, a.height == b.height else { return nil }
        let valid = regions.filter { $0.width > 2 && $0.height > 2 }
        guard !valid.isEmpty else { return nil }
        var sum = 0.0
        var count = 0
        for rect in valid {
            let x0 = max(0, Int(rect.minX * CGFloat(a.width)))
            let y0 = max(0, Int((1 - rect.maxY) * CGFloat(a.height)))
            let x1 = min(a.width, Int(rect.maxX * CGFloat(a.width)))
            let y1 = min(a.height, Int((1 - rect.minY) * CGFloat(a.height)))
            guard x1 - x0 >= 4, y1 - y0 >= 4 else { continue }
            var rp: [UInt8] = []
            var dp: [UInt8] = []
            rp.reserveCapacity((x1 - x0) * (y1 - y0))
            dp.reserveCapacity((x1 - x0) * (y1 - y0))
            for y in y0..<y1 {
                for x in x0..<x1 {
                    rp.append(a.pixels[y * a.width + x])
                    dp.append(b.pixels[y * b.width + x])
                }
            }
            let cropA = LumaImage(width: x1 - x0, height: y1 - y0, pixels: rp, hasAlpha: false, transparentCount: 0)
            let cropB = LumaImage(width: x1 - x0, height: y1 - y0, pixels: dp, hasAlpha: false, transparentCount: 0)
            if let s = score(reference: cropA, distorted: cropB) {
                sum += s
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return sum / Double(count)
    }

    private static func pixelSSIM(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var same = 0
        for i in 0..<a.count where a[i] == b[i] { same += 1 }
        return Double(same) / Double(a.count)
    }
}
