import CoreGraphics
import Foundation

enum ProtectedRegionDetector {
    static func detect(
        luma: LumaImage,
        components: [ConnectedComponent],
        text: RecognizedText?,
        barcodeLike: Bool,
        photo: Bool
    ) -> [ProtectedRegion] {
        var regions: [ProtectedRegion] = []
        if let text {
            for run in text.runs {
                let kind: ProtectedRegionKind
                if run.string.contains(where: \.isNumber) {
                    kind = .numeric
                } else {
                    kind = .text
                }
                regions.append(ProtectedRegion(bounds: run.boundingBox, kind: kind))
            }
        }
        let imageArea = Double(max(luma.count, 1))
        for component in components {
            let ar = component.aspectRatio
            let frac = Double(component.area) / imageArea
            if ar > 8 || ar < 0.12 {
                regions.append(
                    ProtectedRegion(
                        bounds: normalized(component.bounds, width: luma.width, height: luma.height),
                        kind: .thinLine))
            }
            if frac > 0.08 && component.fillRatio > 0.4 && photo {
                regions.append(
                    ProtectedRegion(
                        bounds: normalized(component.bounds, width: luma.width, height: luma.height),
                        kind: .photograph))
            }
        }
        if barcodeLike {
            regions.append(
                ProtectedRegion(bounds: CGRect(x: 0, y: 0, width: 1, height: 1), kind: .qrOrBarcode))
        }
        return regions
    }

    private static func normalized(_ rect: CGRect, width: Int, height: Int) -> CGRect {
        guard width > 0, height > 0 else { return .zero }
        return CGRect(
            x: rect.minX / CGFloat(width),
            y: 1 - rect.maxY / CGFloat(height),
            width: rect.width / CGFloat(width),
            height: rect.height / CGFloat(height)
        )
    }
}
