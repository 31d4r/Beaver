import Foundation

public enum BackgroundReconstructor {
    /// Fills foreground pixels with the mean of nearby background samples using integral images.
    public static func reconstruct(luma: LumaImage, mask: BinaryMask, radius: Int = 12) -> [UInt8] {
        precondition(luma.width == mask.width && luma.height == mask.height)
        var background = luma.pixels
        let w = luma.width
        let h = luma.height
        var weighted = [UInt8](repeating: 0, count: luma.count)
        for i in 0..<luma.count {
            weighted[i] = mask.pixels[i] == 0 ? luma.pixels[i] : 0
        }
        let source = LumaImage(
            width: w, height: h, pixels: weighted, hasAlpha: false, transparentCount: 0)
        let integral = IntegralImage(luma: source)
        var coverage = [UInt8](repeating: 0, count: luma.count)
        for i in 0..<luma.count {
            coverage[i] = mask.pixels[i] == 0 ? 1 : 0
        }
        let coverImage = LumaImage(
            width: w, height: h, pixels: coverage, hasAlpha: false, transparentCount: 0)
        let coverIntegral = IntegralImage(luma: coverImage)

        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                guard mask.pixels[i] == 1 else { continue }
                let x0 = x - radius
                let y0 = y - radius
                let x1 = x + radius + 1
                let y1 = y + radius + 1
                let n = coverIntegral.areaSum(x0: x0, y0: y0, x1: x1, y1: y1)
                if n > 0 {
                    background[i] = UInt8(
                        clamping: integral.areaSum(x0: x0, y0: y0, x1: x1, y1: y1) / n)
                } else {
                    background[i] = 255
                }
            }
        }
        return background
    }
}
