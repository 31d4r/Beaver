import CoreGraphics
import Foundation

/// MRC-inspired page: JPEG background plus masked foreground drawn in a standard CG PDF.
/// This is not ITU-T T.44.
public enum MRCPDFWriter {
    public static func pagePDF(
        layers: MRCLayers,
        pageSize: CGSize,
        backgroundJPEGQuality: Double,
        text: RecognizedText?
    ) throws -> Data {
        guard
            let background = MRCComposer.cgImage(
                from: layers.backgroundLuma, width: layers.width, height: layers.height),
            let foreground = MRCComposer.cgImage(
                from: layers.foregroundLuma, width: layers.width, height: layers.height),
            let mask = MRCComposer.maskImage(layers.mask)
        else { throw CompressionError.encodingFailed }

        let bgJPEG = ImageIOEncoder.jpegImage(background, quality: backgroundJPEGQuality) ?? background

        let data = NSMutableData()
        guard
            let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw CompressionError.encodingFailed }
        var box = CGRect(origin: .zero, size: pageSize)
        context.beginPage(mediaBox: &box)
        context.interpolationQuality = .high
        context.draw(bgJPEG, in: box)
        context.saveGState()
        context.clip(to: box, mask: mask)
        context.draw(foreground, in: box)
        context.restoreGState()
        if let text, !text.isEmpty {
            ScanPDFWriter.drawInvisibleText(text, in: box, context: context)
        }
        context.endPage()
        context.closePDF()
        return data as Data
    }
}
