import CoreGraphics
import Foundation

public struct MRCLayers: Sendable {
    public let mask: BinaryMask
    public let backgroundLuma: [UInt8]
    public let foregroundLuma: [UInt8]
    public let width: Int
    public let height: Int
    public let confidence: Double

    public func reconstructed() -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height)
        for i in 0..<out.count {
            out[i] = mask.pixels[i] == 1 ? foregroundLuma[i] : backgroundLuma[i]
        }
        return out
    }
}

public enum MRCSeparator {
    public static func separate(_ image: CGImage, configuration: SauvolaConfiguration = SauvolaConfiguration())
        -> MRCLayers?
    {
        guard let luma = LumaImage.make(from: image) else { return nil }
        var mask = SauvolaThreshold.binarize(luma, configuration: configuration)
        let components = ConnectedComponents.label(mask)
        let imageArea = Double(max(luma.count, 1))
        var photoLabels = Set<Int>()
        for component in components {
            let frac = Double(component.area) / imageArea
            if frac > 0.12 && component.fillRatio > 0.55 {
                photoLabels.insert(component.label)
            }
        }
        if !photoLabels.isEmpty {
            let labeled = labelMap(mask)
            for i in 0..<mask.pixels.count where photoLabels.contains(labeled[i]) {
                mask.pixels[i] = 0
            }
        }
        let foregroundCount = mask.pixels.reduce(0) { $0 + Int($1) }
        let coverage = Double(foregroundCount) / imageArea
        var confidence = 0.8
        if coverage < 0.01 || coverage > 0.55 { confidence = 0.35 }
        let background = BackgroundReconstructor.reconstruct(luma: luma, mask: mask)
        var foreground = luma.pixels
        for i in 0..<foreground.count where mask.pixels[i] == 0 {
            foreground[i] = 255
        }
        return MRCLayers(
            mask: mask,
            backgroundLuma: background,
            foregroundLuma: foreground,
            width: luma.width,
            height: luma.height,
            confidence: confidence
        )
    }

    private static func labelMap(_ mask: BinaryMask) -> [Int] {
        let w = mask.width
        let h = mask.height
        var labels = [Int](repeating: 0, count: w * h)
        var parent: [Int] = [0]
        var next = 1
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x {
                parent[x] = parent[parent[x]]
                x = parent[x]
            }
            return x
        }
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                guard mask.pixels[i] == 1 else { continue }
                var n: [Int] = []
                if x > 0, labels[i - 1] != 0 { n.append(labels[i - 1]) }
                if y > 0, labels[i - w] != 0 { n.append(labels[i - w]) }
                if x > 0, y > 0, labels[i - w - 1] != 0 { n.append(labels[i - w - 1]) }
                if x + 1 < w, y > 0, labels[i - w + 1] != 0 { n.append(labels[i - w + 1]) }
                if n.isEmpty {
                    parent.append(next)
                    labels[i] = next
                    next += 1
                } else {
                    labels[i] = n[0]
                    let r0 = find(n[0])
                    for extra in n.dropFirst() {
                        let r = find(extra)
                        if r != r0 { parent[r] = r0 }
                    }
                }
            }
        }
        for i in 0..<labels.count where labels[i] != 0 {
            labels[i] = find(labels[i])
        }
        return labels
    }
}
