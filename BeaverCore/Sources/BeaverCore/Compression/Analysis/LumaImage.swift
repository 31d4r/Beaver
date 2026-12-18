import CoreGraphics
import Foundation

enum BACELimits {
    static let maxPixelSide = 16_384
    static let maxPixelCount = 80_000_000
}

public struct LumaImage: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]
    public let hasAlpha: Bool
    public let transparentCount: Int

    public init(width: Int, height: Int, pixels: [UInt8], hasAlpha: Bool, transparentCount: Int) {
        self.width = width
        self.height = height
        self.pixels = pixels
        self.hasAlpha = hasAlpha
        self.transparentCount = transparentCount
    }

    var count: Int { width * height }

    subscript(x: Int, y: Int) -> UInt8 {
        pixels[y * width + x]
    }

    public static func make(from image: CGImage, maxSide: Int? = nil) -> LumaImage? {
        let sourceWidth = image.width
        let sourceHeight = image.height
        guard sourceWidth > 0, sourceHeight > 0 else { return nil }
        guard sourceWidth <= BACELimits.maxPixelSide, sourceHeight <= BACELimits.maxPixelSide else { return nil }
        guard sourceWidth <= BACELimits.maxPixelCount / sourceHeight else { return nil }

        var width = sourceWidth
        var height = sourceHeight
        if let maxSide, max(width, height) > maxSide {
            let scale = Double(maxSide) / Double(max(width, height))
            width = max(1, Int((Double(sourceWidth) * scale).rounded()))
            height = max(1, Int((Double(sourceHeight) * scale).rounded()))
        }

        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let buffer = data.bindMemory(to: UInt8.self, capacity: width * height)
        let pixels = Array(UnsafeBufferPointer(start: buffer, count: width * height))

        let alpha = image.alphaInfo
        let hasAlpha: Bool
        switch alpha {
        case .none, .noneSkipLast, .noneSkipFirst:
            hasAlpha = false
        case .premultipliedLast, .premultipliedFirst, .last, .first, .alphaOnly:
            hasAlpha = true
        @unknown default:
            hasAlpha = false
        }
        return LumaImage(
            width: width, height: height, pixels: pixels, hasAlpha: hasAlpha, transparentCount: 0)
    }

    func downsampled(maxSide: Int) -> LumaImage {
        guard max(width, height) > maxSide else { return self }
        let scale = Double(maxSide) / Double(max(width, height))
        let newWidth = max(1, Int((Double(width) * scale).rounded()))
        let newHeight = max(1, Int((Double(height) * scale).rounded()))
        var out = [UInt8](repeating: 0, count: newWidth * newHeight)
        for y in 0..<newHeight {
            let sy = min(height - 1, y * height / newHeight)
            for x in 0..<newWidth {
                let sx = min(width - 1, x * width / newWidth)
                out[y * newWidth + x] = pixels[sy * width + sx]
            }
        }
        return LumaImage(
            width: newWidth, height: newHeight, pixels: out, hasAlpha: hasAlpha,
            transparentCount: transparentCount)
    }
}

enum RGBAImage {
    static func pixelsEqual(_ a: CGImage, _ b: CGImage) -> Bool {
        guard a.width == b.width, a.height == b.height else { return false }
        guard let left = rgba(a), let right = rgba(b) else { return false }
        return left == right
    }

    static func rgba(_ image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let buffer = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        return Array(UnsafeBufferPointer(start: buffer, count: width * height * 4))
    }

    static func colorStats(
        _ image: CGImage,
        maxSide: Int = 512
    ) -> (uniqueApprox: Int, chromaMean: Double, isGrayscale: Bool)? {
        let sampled = downsampled(image, maxSide: maxSide) ?? image
        guard let pixels = rgba(sampled) else { return nil }
        var occupied = Set<UInt16>()
        var chromaSum = 0.0
        var gray = true
        let count = pixels.count / 4
        for i in 0..<count {
            let r = pixels[i * 4]
            let g = pixels[i * 4 + 1]
            let b = pixels[i * 4 + 2]
            if r != g || g != b { gray = false }
            let chroma = abs(Int(r) - Int(g)) + abs(Int(g) - Int(b))
            chromaSum += Double(chroma)
            let key = (UInt16(r) / 16) << 8 | (UInt16(g) / 16) << 4 | (UInt16(b) / 16)
            occupied.insert(key)
        }
        return (occupied.count, chromaSum / Double(max(count, 1)), gray)
    }

    static func downsampled(_ image: CGImage, maxSide: Int) -> CGImage? {
        let longest = max(image.width, image.height)
        guard longest > maxSide, maxSide > 0 else { return image }
        let scale = Double(maxSide) / Double(longest)
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
