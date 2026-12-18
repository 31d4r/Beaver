import CoreGraphics
import Foundation

public struct ConnectedComponent: Sendable, Equatable {
    public let label: Int
    public let minX: Int
    public let minY: Int
    public let maxX: Int
    public let maxY: Int
    public let area: Int

    public var width: Int { maxX - minX + 1 }
    public var height: Int { maxY - minY + 1 }
    public var aspectRatio: Double {
        height == 0 ? 0 : Double(width) / Double(height)
    }
    public var fillRatio: Double {
        let box = width * height
        return box == 0 ? 0 : Double(area) / Double(box)
    }
    public var bounds: CGRect {
        CGRect(x: minX, y: minY, width: width, height: height)
    }
}

public enum ConnectedComponents {
    /// 8-connected two-pass Union-Find. Foreground is 1.
    public static func label(_ mask: BinaryMask) -> [ConnectedComponent] {
        let w = mask.width
        let h = mask.height
        guard w > 0, h > 0, mask.pixels.count == w * h else { return [] }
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
        func union(_ a: Int, _ b: Int) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                guard mask.pixels[i] == 1 else { continue }
                var neighbors: [Int] = []
                if x > 0, labels[i - 1] != 0 { neighbors.append(labels[i - 1]) }
                if y > 0, labels[i - w] != 0 { neighbors.append(labels[i - w]) }
                if x > 0, y > 0, labels[i - w - 1] != 0 { neighbors.append(labels[i - w - 1]) }
                if x + 1 < w, y > 0, labels[i - w + 1] != 0 { neighbors.append(labels[i - w + 1]) }
                if neighbors.isEmpty {
                    parent.append(next)
                    labels[i] = next
                    next += 1
                } else {
                    let first = neighbors[0]
                    labels[i] = first
                    for extra in neighbors.dropFirst() { union(first, extra) }
                }
            }
        }

        var minX = [Int](repeating: w, count: next)
        var minY = [Int](repeating: h, count: next)
        var maxX = [Int](repeating: -1, count: next)
        var maxY = [Int](repeating: -1, count: next)
        var area = [Int](repeating: 0, count: next)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                var lab = labels[i]
                guard lab != 0 else { continue }
                lab = find(lab)
                labels[i] = lab
                minX[lab] = min(minX[lab], x)
                minY[lab] = min(minY[lab], y)
                maxX[lab] = max(maxX[lab], x)
                maxY[lab] = max(maxY[lab], y)
                area[lab] += 1
            }
        }

        var result: [ConnectedComponent] = []
        result.reserveCapacity(next)
        for lab in 1..<next where parent[lab] == lab && area[lab] > 0 {
            result.append(
                ConnectedComponent(
                    label: lab, minX: minX[lab], minY: minY[lab], maxX: maxX[lab], maxY: maxY[lab],
                    area: area[lab]))
        }
        return result
    }
}
