import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageIOEncoder {
    public static func encode(
        _ image: CGImage,
        format: PageExportFormat,
        quality: Double? = nil,
        dpi: CGFloat? = nil
    ) -> Data? {
        guard format.isImage else { return nil }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data as CFMutableData,
                format.contentType.identifier as CFString,
                1,
                nil
            )
        else { return nil }

        var properties: [CFString: Any] = [:]
        if let dpi, dpi > 0 {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
        }
        if format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = quality ?? 0.85
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    public static func decode(_ data: Data) -> CGImage? {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func jpegImage(_ image: CGImage, quality: Double) -> CGImage? {
        guard let data = encode(image, format: .jpeg, quality: quality) else { return nil }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            jpegDataProviderSource: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
