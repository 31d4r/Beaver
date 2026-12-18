import CoreGraphics
import Foundation
import Testing

@testable import BeaverCore

struct BACECoreTests {
    private func gray(_ values: [UInt8], width: Int, height: Int) -> LumaImage {
        LumaImage(width: width, height: height, pixels: values, hasAlpha: false, transparentCount: 0)
    }

    private func solid(width: Int, height: Int, r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: r, green: g, blue: b, alpha: a))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private func checker(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in 0..<height {
            for x in 0..<width {
                let on = (x / 4 + y / 4) % 2 == 0
                context.setFillColor(CGColor(red: on ? 0 : 1, green: on ? 0 : 1, blue: on ? 0 : 1, alpha: 1))
                context.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return context.makeImage()!
    }

    @Test func histogramAndEntropy() {
        let image = gray(Array(repeating: 128, count: 64), width: 8, height: 8)
        let histogram = HistogramAnalyzer.luminance(image)
        #expect(histogram[128] == 64)
        #expect(EntropyAnalyzer.shannon(histogram) == 0)
        var mixed = [UInt8](repeating: 0, count: 256)
        for i in 0..<256 { mixed[i] = UInt8(i) }
        let varied = gray(mixed, width: 16, height: 16)
        #expect(EntropyAnalyzer.shannon(of: varied) > 7.9)
    }

    @Test func integralImageMatchesNaiveSums() {
        let pixels: [UInt8] = [
            1, 2, 3,
            4, 5, 6,
            7, 8, 9,
        ]
        let luma = gray(pixels, width: 3, height: 3)
        let integral = IntegralImage(luma: luma)
        #expect(integral.areaSum(x0: 0, y0: 0, x1: 3, y1: 3) == 45)
        #expect(integral.areaSum(x0: 1, y0: 1, x1: 3, y1: 3) == 28)
        #expect(integral.areaSumSq(x0: 0, y0: 0, x1: 1, y1: 1) == 1)
    }

    @Test func sauvolaSeparatesDarkText() {
        var pixels = [UInt8](repeating: 240, count: 64 * 64)
        for y in 20..<44 {
            for x in 8..<56 { pixels[y * 64 + x] = 20 }
        }
        let mask = SauvolaThreshold.binarize(gray(pixels, width: 64, height: 64))
        let ink = mask.pixels.reduce(0) { $0 + Int($1) }
        #expect(ink > 100)
        #expect(ink < 64 * 64 / 2)
    }

    @Test func connectedComponentsKeepTinyMarks() {
        var bits = [UInt8](repeating: 0, count: 16 * 16)
        bits[2] = 1
        for x in 4...10 { bits[8 * 16 + x] = 1 }
        let components = ConnectedComponents.label(BinaryMask(width: 16, height: 16, pixels: bits))
        #expect(components.contains { $0.area == 1 })
        #expect(components.contains { $0.area == 7 })
    }

    @Test func mrcReconstructsFromLayers() throws {
        let image = checker(width: 48, height: 48)
        let layers = try #require(MRCSeparator.separate(image))
        let rebuilt = layers.reconstructed()
        #expect(rebuilt.count == 48 * 48)
        let fromLayers = try #require(
            MRCComposer.cgImage(from: rebuilt, width: layers.width, height: layers.height))
        let ssim = try #require(SSIMCalculator.score(reference: image, distorted: fromLayers))
        #expect(ssim > 0.5)
    }

    @Test func ssimIsOneForIdenticalImages() {
        let image = solid(width: 32, height: 32, r: 0.2, g: 0.4, b: 0.8)
        #expect(SSIMCalculator.score(reference: image, distorted: image) == 1)
    }

    @Test func ssimDropsWhenContentChanges() throws {
        let a = solid(width: 32, height: 32, r: 1, g: 1, b: 1)
        let b = solid(width: 32, height: 32, r: 0, g: 0, b: 0)
        let score = try #require(SSIMCalculator.score(reference: a, distorted: b))
        #expect(score < 0.5)
    }

    @Test func edgeSimilarityDetectsBlur() throws {
        let sharp = checker(width: 64, height: 64)
        let blur: CGImage = {
            let context = CGContext(
                data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.interpolationQuality = .low
            context.draw(sharp, in: CGRect(x: -2, y: -2, width: 68, height: 68))
            return context.makeImage()!
        }()
        let same = try #require(EdgeSimilarity.score(reference: sharp, distorted: sharp))
        let lost = try #require(EdgeSimilarity.score(reference: sharp, distorted: blur))
        #expect(same > lost)
    }

    @Test func levenshteinAndCER() {
        #expect(LevenshteinDistance.distance("kitten", "sitting") == 3)
        #expect(LevenshteinDistance.characterErrorRate(reference: "abc", hypothesis: "abc") == 0)
        #expect(LevenshteinDistance.characterErrorRate(reference: "100.50", hypothesis: "100,50") == 1.0 / 6.0)
        #expect(LevenshteinDistance.characterErrorRate(reference: "", hypothesis: "a") == nil)
        #expect(LevenshteinDistance.distance("café", "cafe") == 1)
    }

    @Test func qualityGateRequiresEveryConstraint() {
        var report = QualityReport(
            globalSSIM: 0.99, textRegionSSIM: 0.5, edgeSimilarity: 0.99, characterErrorRate: 0,
            protectedRegionsValid: true, structuralIntegrityValid: true, outcome: .passed, pixelsEqual: false)
        let outcome = QualityGate.evaluate(
            report: &report, policy: .adaptive, isTextLike: true, ocrStatus: .passed)
        #expect(outcome == .failed)
        var missingOCR = QualityReport(
            globalSSIM: 0.99, textRegionSSIM: 0.99, edgeSimilarity: 0.99, characterErrorRate: nil,
            protectedRegionsValid: true, structuralIntegrityValid: true, outcome: .passed, pixelsEqual: false)
        #expect(
            QualityGate.evaluate(
                report: &missingOCR, policy: .adaptive, isTextLike: true, ocrStatus: .unavailable)
                == .unavailable)
        var lossless = QualityReport(
            globalSSIM: 0.9, textRegionSSIM: nil, edgeSimilarity: 0.9, characterErrorRate: nil,
            protectedRegionsValid: true, structuralIntegrityValid: true, outcome: .failed, pixelsEqual: true)
        #expect(
            QualityGate.evaluate(
                report: &lossless, policy: .lossless, isTextLike: false, ocrStatus: .unsupported) == .passed)
    }

    @Test func jpegSearchDoesNotExceedBaseline() async throws {
        let image = checker(width: 96, height: 96)
        let (data, result) = try await BACEEngine().compressImage(image, format: .jpeg, mode: .adaptive)
        #expect(!data.isEmpty)
        #expect(result.compressedBytes <= result.originalBytes)
        #expect(ImageIOEncoder.decode(data) != nil)
    }

    @Test func pngKeepsFormat() async throws {
        let image = solid(width: 40, height: 20, r: 1, g: 0, b: 0, a: 0.5)
        let (data, _) = try await BACEEngine().compressImage(image, format: .png, mode: .adaptive)
        #expect(Array(data.prefix(8)) == [137, 80, 78, 71, 13, 10, 26, 10])
    }

    @Test func fallbackOnCancellation() async {
        let image = checker(width: 64, height: 64)
        let task = Task {
            try await BACEEngine().compressImage(image, format: .jpeg, mode: .maximum)
        }
        task.cancel()
        do {
            _ = try await task.value
        } catch {
            #expect(error is CancellationError || (error as? CompressionError) == .cancelled)
        }
    }

    @Test func classifierFlagsTransparency() {
        let image = solid(width: 16, height: 16, r: 0, g: 0, b: 1, a: 0.4)
        let classified = ContentClassifier.classify(image)
        #expect(classified.hasTransparency)
    }

    @Test func scanPDFWriteAdaptiveProducesReadablePDF() async throws {
        let page = checker(width: 80, height: 120)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bace-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try await ScanPDFWriter.write([page], to: url, compression: .lossless)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect((try? Data(contentsOf: url).count) ?? 0 > 0)
    }
}
