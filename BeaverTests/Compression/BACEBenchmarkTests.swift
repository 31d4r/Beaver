import CoreGraphics
import Testing

@testable import BeaverCore

struct BACEBenchmarkTests {
    @Test func recordsMeasuredJPEGAdaptiveRun() async throws {
        let context = CGContext(
            data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in 0..<64 {
            context.setFillColor(
                CGColor(red: CGFloat(y) / 63, green: 0.2, blue: 1 - CGFloat(y) / 63, alpha: 1))
            context.fill(CGRect(x: 0, y: y, width: 64, height: 1))
        }
        let image = try #require(context.makeImage())
        let record = try await BACEBenchmark.measure(
            category: "gradient", image: image, format: .jpeg, mode: .adaptive)
        #expect(record.exportedBytes > 0)
        #expect(record.referenceBytes > 0)
        #expect(record.candidateCount >= 1)
    }
}
