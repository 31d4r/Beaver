import CoreGraphics
import Foundation

public enum ContentKind: Sendable, Equatable {
    case photograph
    case scannedText
    case blackAndWhiteDocument
    case grayscaleDocument
    case colorDocument
    case mixedContent
    case screenshot
    case technicalDrawing
    case lineArt
    case tableDocument
    case signedOrStamped
    case barcode
    case transparentImage
    case digitalPDFPage
    case scannedPDFPage
    case hybridPDFPage
}

public enum ProtectedRegionKind: Sendable, Equatable {
    case text
    case numeric
    case signature
    case handwriting
    case stamp
    case qrOrBarcode
    case technicalDrawing
    case thinLine
    case table
    case photograph
    case unknown
}

public struct ProtectedRegion: Sendable, Equatable {
    public let bounds: CGRect
    public let kind: ProtectedRegionKind
}

public struct ContentClassification: Sendable, Equatable {
    public let kind: ContentKind
    public let confidence: Double
    public let hasTransparency: Bool
    public let isTextLike: Bool
    public let isPhotographLike: Bool
    public let protectedRegions: [ProtectedRegion]
    public let entropy: Double
    public let edgeDensity: Double
}

public enum ContentClassifier {
    public static func classify(
        _ image: CGImage,
        pdfKind: PDFPageKind? = nil,
        text: RecognizedText? = nil
    ) -> ContentClassification {
        guard let luma = LumaImage.make(from: image, maxSide: 512) else {
            return ContentClassification(
                kind: .mixedContent, confidence: 0, hasTransparency: false, isTextLike: true,
                isPhotographLike: false, protectedRegions: [], entropy: 0, edgeDensity: 0)
        }
        let histogram = HistogramAnalyzer.luminance(luma)
        let entropy = EntropyAnalyzer.shannon(histogram)
        let occupancy = HistogramAnalyzer.occupancy(histogram)
        let edges = EdgeAnalyzer.density(luma)
        let contrast = EdgeAnalyzer.localContrast(luma)
        let colors = RGBAImage.colorStats(image)
        let chroma = colors?.chromaMean ?? 0
        let grayscale = colors?.isGrayscale ?? true
        let unique = colors?.uniqueApprox ?? 0
        let alpha = hasTransparency(image)
        let textCoverage = TextRegionDetector.coverage(
            TextRegionDetector.regions(from: text ?? RecognizedText(runs: [])))
        let components = ConnectedComponents.label(binary(from: luma))
        let barcodeLike = isBarcodeLike(components, imageSize: CGSize(width: luma.width, height: luma.height))
        let lineArt = occupancy < 24 && edges > 0.04 && entropy < 4.5
        let screenshot = occupancy < 80 && unique < 200 && entropy < 6 && chroma > 8
        let photo = entropy > 6.5 && edges < 0.18 && unique > 400
        let bw = occupancy <= 4 && grayscale
        let scannedText = textCoverage > 0.04 || (edges > 0.08 && entropy < 6 && !photo)

        let kind: ContentKind
        var confidence = 0.55
        if let pdfKind {
            switch pdfKind {
            case .digital:
                kind = .digitalPDFPage
                confidence = 0.8
            case .scanned:
                kind = .scannedPDFPage
                confidence = 0.75
            case .hybrid:
                kind = .hybridPDFPage
                confidence = 0.6
            case .signed, .encrypted, .unsupported:
                kind = .hybridPDFPage
                confidence = 0.3
            }
        } else if alpha {
            kind = .transparentImage
            confidence = 0.9
        } else if barcodeLike {
            kind = .barcode
            confidence = 0.7
        } else if photo && !scannedText {
            kind = .photograph
            confidence = min(0.9, 0.5 + entropy / 16)
        } else if screenshot && !scannedText {
            kind = .screenshot
            confidence = 0.65
        } else if bw && scannedText {
            kind = .blackAndWhiteDocument
            confidence = 0.75
        } else if lineArt {
            kind = grayscale ? .technicalDrawing : .lineArt
            confidence = 0.65
        } else if scannedText && grayscale {
            kind = occupancy < 32 ? .blackAndWhiteDocument : .grayscaleDocument
            confidence = 0.7
        } else if scannedText {
            kind = chroma > 12 ? .colorDocument : .grayscaleDocument
            confidence = 0.65
        } else if photo {
            kind = .mixedContent
            confidence = 0.5
        } else {
            kind = .mixedContent
            confidence = 0.4
        }

        if contrast < 0.02 && scannedText { confidence *= 0.7 }

        let isTextLike: Bool
        switch kind {
        case .scannedText, .blackAndWhiteDocument, .grayscaleDocument, .colorDocument, .tableDocument,
            .digitalPDFPage, .scannedPDFPage, .barcode, .technicalDrawing, .lineArt:
            isTextLike = true
        case .photograph, .transparentImage:
            isTextLike = false
        case .mixedContent, .screenshot, .signedOrStamped, .hybridPDFPage:
            isTextLike = textCoverage > 0.02 || scannedText
        }

        let protected = ProtectedRegionDetector.detect(
            luma: luma, components: components, text: text, barcodeLike: barcodeLike, photo: photo)

        return ContentClassification(
            kind: kind,
            confidence: min(1, max(0, confidence)),
            hasTransparency: alpha,
            isTextLike: isTextLike,
            isPhotographLike: photo && !isTextLike,
            protectedRegions: protected,
            entropy: entropy,
            edgeDensity: edges
        )
    }

    public static func hasTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .premultipliedLast, .premultipliedFirst, .last, .first:
            return image.alphaInfo != .noneSkipLast
        case .alphaOnly:
            return true
        case .none, .noneSkipLast, .noneSkipFirst:
            return false
        @unknown default:
            return false
        }
    }

    private static func binary(from luma: LumaImage) -> BinaryMask {
        var bits = [UInt8](repeating: 0, count: luma.count)
        for i in 0..<luma.count {
            bits[i] = luma.pixels[i] < 200 ? 1 : 0
        }
        return BinaryMask(width: luma.width, height: luma.height, pixels: bits)
    }

    private static func isBarcodeLike(_ components: [ConnectedComponent], imageSize: CGSize) -> Bool {
        let area = imageSize.width * imageSize.height
        guard area > 0 else { return false }
        let narrow = components.filter {
            let ar = $0.aspectRatio
            return (ar > 4 || ar < 0.25) && $0.area > 8
        }
        return narrow.count >= 12
    }
}
