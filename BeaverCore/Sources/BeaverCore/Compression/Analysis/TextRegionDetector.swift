import CoreGraphics
import Foundation

struct TextRegion: Sendable, Equatable {
    let boundingBox: CGRect
    let string: String
}

enum TextRegionDetector {
    static func regions(from text: RecognizedText) -> [TextRegion] {
        text.runs.map { TextRegion(boundingBox: $0.boundingBox, string: $0.string) }
    }

    static func coverage(_ regions: [TextRegion]) -> Double {
        guard !regions.isEmpty else { return 0 }
        return min(1, regions.reduce(0.0) { $0 + $1.boundingBox.width * $1.boundingBox.height })
    }
}
