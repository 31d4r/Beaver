import CoreGraphics
import Foundation

enum PDFRasterEncoder {
    static func pdf(
        pages: [(image: CGImage, size: CGSize)],
        text: [RecognizedText?]
    ) throws -> Data {
        guard !pages.isEmpty else { throw CompressionError.invalidInput }
        let data = NSMutableData()
        guard
            let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: nil, nil)
        else { throw CompressionError.encodingFailed }

        for (index, page) in pages.enumerated() {
            var box = CGRect(origin: .zero, size: page.size)
            guard box.width > 0, box.height > 0 else { throw CompressionError.invalidInput }
            context.beginPage(mediaBox: &box)
            context.interpolationQuality = .high
            context.draw(page.image, in: box)
            if text.indices.contains(index), let recognized = text[index], !recognized.isEmpty {
                ScanPDFWriter.drawInvisibleText(recognized, in: box, context: context)
            }
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }
}
