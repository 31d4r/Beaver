import CoreGraphics
import Foundation

public enum OCRValidator {
    public static func characterErrorRate(reference: RecognizedText, hypothesis: RecognizedText) -> Double? {
        LevenshteinDistance.characterErrorRate(reference: reference.string, hypothesis: hypothesis.string)
    }

    public static func recognizeIfNeeded(_ image: CGImage, isTextLike: Bool) async -> (
        text: RecognizedText?, status: QualityGateOutcome
    ) {
        guard isTextLike else { return (nil, .unsupported) }
        do {
            let text = try await TextRecognizer.recognize(in: image)
            return (text, .passed)
        } catch TextRecognizer.Error.cancelled {
            return (nil, .unavailable)
        } catch {
            return (nil, .unavailable)
        }
    }

    public static func compare(
        reference: RecognizedText?,
        candidateImage: CGImage,
        isTextLike: Bool,
        policy: CompressionPolicy
    ) async -> (cer: Double?, status: QualityGateOutcome) {
        guard isTextLike else { return (nil, .unsupported) }
        guard let reference, !reference.string.isEmpty else { return (nil, .unsupported) }
        do {
            try Task.checkCancellation()
            let hypothesis = try await TextRecognizer.recognize(in: candidateImage)
            guard let cer = characterErrorRate(reference: reference, hypothesis: hypothesis) else {
                return (nil, .unavailable)
            }
            if cer > policy.maxCharacterErrorRate { return (cer, .failed) }
            return (cer, .passed)
        } catch is CancellationError {
            return (nil, .unavailable)
        } catch TextRecognizer.Error.cancelled {
            return (nil, .unavailable)
        } catch {
            return (nil, .unavailable)
        }
    }
}
