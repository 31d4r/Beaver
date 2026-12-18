import Foundation

enum EdgeAnalyzer {
    static func sobelMagnitude(_ image: LumaImage) -> [Float] {
        let w = image.width
        let h = image.height
        var out = [Float](repeating: 0, count: w * h)
        guard w > 2, h > 2 else { return out }
        image.pixels.withUnsafeBufferPointer { src in
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let a = Float(src[(y - 1) * w + (x - 1)])
                    let b = Float(src[(y - 1) * w + x])
                    let c = Float(src[(y - 1) * w + (x + 1)])
                    let d = Float(src[y * w + (x - 1)])
                    let f = Float(src[y * w + (x + 1)])
                    let g = Float(src[(y + 1) * w + (x - 1)])
                    let i = Float(src[(y + 1) * w + x])
                    let j = Float(src[(y + 1) * w + (x + 1)])
                    let gx = -a + c - 2 * d + 2 * f - g + j
                    let gy = -a - 2 * b - c + g + 2 * i + j
                    out[y * w + x] = sqrt(gx * gx + gy * gy)
                }
            }
        }
        return out
    }

    static func density(_ image: LumaImage, threshold: Float = 80) -> Double {
        let mag = sobelMagnitude(image)
        let hits = mag.reduce(0) { $0 + ($1 >= threshold ? 1 : 0) }
        return Double(hits) / Double(max(mag.count, 1))
    }

    static func localContrast(_ image: LumaImage) -> Double {
        let w = image.width
        let h = image.height
        guard w > 2, h > 2 else { return 0 }
        var sum = 0.0
        var n = 0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let c = Int(image[x, y])
                let neighbors = [
                    Int(image[x - 1, y]), Int(image[x + 1, y]), Int(image[x, y - 1]), Int(image[x, y + 1]),
                ]
                let mean = neighbors.reduce(0, +) / neighbors.count
                sum += Double(abs(c - mean))
                n += 1
            }
        }
        return n == 0 ? 0 : sum / Double(n) / 255.0
    }
}
