import CoreGraphics
import Foundation

enum RateDistortionOptimizer {
    static func compressImage(
        _ image: CGImage,
        format: PageExportFormat,
        mode: CompressionMode,
        dpi: CGFloat?,
        classification: ContentClassification,
        referenceText: RecognizedText?
    ) async throws -> (Data, CompressionResult) {
        try Task.checkCancellation()
        let policy = CompressionPolicy.policy(for: mode)
        let started = ContinuousClock.now
        guard image.width > 0, image.height > 0 else { throw CompressionError.invalidInput }
        guard image.width <= BACELimits.maxPixelSide, image.height <= BACELimits.maxPixelSide else {
            throw CompressionError.tooLarge
        }
        guard image.width <= BACELimits.maxPixelCount / max(image.height, 1) else {
            throw CompressionError.tooLarge
        }

        let baselineQuality: Double = format == .jpeg ? (mode == .lossless ? 1.0 : 0.85) : 1.0
        guard let baseline = ImageIOEncoder.encode(image, format: format, quality: baselineQuality, dpi: dpi)
        else { throw CompressionError.encodingFailed }

        let sourceLuma = LumaImage.make(from: image, maxSide: policy.validationMaxSide)

        if format == .png || !policy.allowLossyJPEG {
            let decoded = ImageIOEncoder.decode(baseline)
            let pixelsEqual = decoded.map { RGBAImage.pixelsEqual(image, $0) } ?? false
            let report = try await report(
                source: image, decoded: decoded, classification: classification,
                referenceText: referenceText, policy: policy, pixelsEqual: pixelsEqual, includeOCR: false,
                sourceLuma: sourceLuma)
            let duration = ContinuousClock.now - started
            return (
                baseline,
                CompressionResult(
                    originalBytes: baseline.count,
                    compressedBytes: baseline.count,
                    qualityReport: report,
                    processingDuration: duration,
                    usedMRC: false,
                    usedFallback: false,
                    candidateCount: 1,
                    selectedCodec: format == .png ? "png" : "jpeg"
                )
            )
        }

        var cache = CandidateCache()
        var qualities = policy.jpegQualities
        if classification.confidence < 0.5 {
            qualities = qualities.filter { $0 >= 0.7 }
        }
        if classification.isTextLike {
            qualities = qualities.filter { $0 >= 0.55 }
        }

        var best: CompressionCandidate?
        var evaluated = 1
        for quality in qualities {
            try Task.checkCancellation()
            if evaluated >= policy.maxCandidates { break }
            guard
                let data = cache.data(
                    for: "jpeg-\(quality)",
                    encode: {
                        ImageIOEncoder.encode(image, format: .jpeg, quality: quality, dpi: dpi)
                    })
            else { continue }
            evaluated += 1
            if data.count >= (best?.data.count ?? baseline.count) { continue }
            guard let decoded = ImageIOEncoder.decode(data) else { continue }
            let coarseSource = LumaImage.make(from: image, maxSide: 256)
            let coarseDecoded = LumaImage.make(from: decoded, maxSide: 256)
            if let a = coarseSource, let b = coarseDecoded, let ssim = SSIMCalculator.score(reference: a, distorted: b),
                ssim < policy.minGlobalSSIM - 0.04
            {
                continue
            }
            let qualityReport = try await report(
                source: image, decoded: decoded, classification: classification,
                referenceText: referenceText, policy: policy, pixelsEqual: false, includeOCR: false,
                sourceLuma: sourceLuma)
            var mutable = qualityReport
            let outcome = QualityGate.evaluate(
                report: &mutable, policy: policy, isTextLike: false,
                ocrStatus: .unsupported)
            guard outcome == .passed else { continue }
            best = CompressionCandidate(
                data: data, codec: "jpeg", jpegQuality: quality, backgroundDPI: nil, usedMRC: false,
                report: mutable)
        }

        if var best, best.data.count < baseline.count {
            if classification.isTextLike, let decoded = ImageIOEncoder.decode(best.data) {
                let reference: RecognizedText?
                if let referenceText {
                    reference = referenceText
                } else {
                    reference = try? await TextRecognizer.recognize(in: image)
                }
                let withOCR = try await report(
                    source: image, decoded: decoded, classification: classification,
                    referenceText: reference, policy: policy, pixelsEqual: false, includeOCR: true,
                    sourceLuma: sourceLuma)
                var mutable = withOCR
                let outcome = QualityGate.evaluate(
                    report: &mutable, policy: policy, isTextLike: true,
                    ocrStatus: ocrOutcome(withOCR, isTextLike: true, policy: policy))
                if outcome != .passed {
                    let duration = ContinuousClock.now - started
                    return (
                        baseline,
                        CompressionResult(
                            originalBytes: baseline.count,
                            compressedBytes: baseline.count,
                            qualityReport: mutable,
                            processingDuration: duration,
                            usedMRC: false,
                            usedFallback: true,
                            candidateCount: evaluated,
                            selectedCodec: "jpeg"
                        )
                    )
                }
                best.report = mutable
            }
            let duration = ContinuousClock.now - started
            return (
                best.data,
                CompressionResult(
                    originalBytes: baseline.count,
                    compressedBytes: best.data.count,
                    qualityReport: best.report,
                    processingDuration: duration,
                    usedMRC: false,
                    usedFallback: false,
                    candidateCount: evaluated,
                    selectedCodec: "jpeg"
                )
            )
        }

        let duration = ContinuousClock.now - started
        return (
            baseline,
            CompressionResult(
                originalBytes: baseline.count,
                compressedBytes: baseline.count,
                qualityReport: nil,
                processingDuration: duration,
                usedMRC: false,
                usedFallback: true,
                candidateCount: evaluated,
                selectedCodec: format == .jpeg ? "jpeg" : "png"
            )
        )
    }

    static func compressRasterPDFPage(
        _ image: CGImage,
        pageSize: CGSize,
        mode: CompressionMode,
        text: RecognizedText?,
        classification: ContentClassification
    ) async throws -> (Data, CompressionResult, Bool) {
        try Task.checkCancellation()
        let policy = CompressionPolicy.policy(for: mode)
        let started = ContinuousClock.now
        let baselineQuality = mode == .lossless ? 1.0 : ScanPDFWriter.defaultQuality
        let baselineImage = ImageIOEncoder.jpegImage(image, quality: baselineQuality) ?? image
        let baseline = try PDFRasterEncoder.pdf(pages: [(baselineImage, pageSize)], text: [text])

        if !policy.allowLossyJPEG {
            let duration = ContinuousClock.now - started
            return (
                baseline,
                CompressionResult(
                    originalBytes: baseline.count, compressedBytes: baseline.count, qualityReport: nil,
                    processingDuration: duration, usedMRC: false, usedFallback: false, candidateCount: 1,
                    selectedCodec: "jpeg-pdf"),
                false
            )
        }

        var bestData = baseline
        var bestReport: QualityReport?
        var usedMRC = false
        var evaluated = 1
        var usedFallback = true
        let sourceLuma = LumaImage.make(from: image, maxSide: policy.validationMaxSide)

        for quality in policy.jpegQualities where evaluated < policy.maxCandidates {
            try Task.checkCancellation()
            evaluated += 1
            guard let jpeg = ImageIOEncoder.jpegImage(image, quality: quality) else { continue }
            let data = try PDFRasterEncoder.pdf(pages: [(jpeg, pageSize)], text: [text])
            if data.count >= bestData.count { continue }
            if await accepts(
                source: image, decoded: jpeg, classification: classification, text: text, policy: policy,
                includeOCR: false, sourceLuma: sourceLuma)
            {
                bestData = data
                usedMRC = false
                usedFallback = false
            }
        }

        if policy.allowMRC, classification.isTextLike, classification.confidence >= 0.5,
            !classification.isPhotographLike, evaluated < policy.maxCandidates
        {
            if let layers = MRCSeparator.separate(image), layers.confidence >= 0.5 {
                let longestPixels = max(image.width, image.height)
                let longestPoints = max(pageSize.width, pageSize.height)
                let nativeDPI = longestPoints > 0 ? Double(longestPixels) * 72 / Double(longestPoints) : 150
                for dpi in policy.backgroundDPICandidates where evaluated < policy.maxCandidates {
                    try Task.checkCancellation()
                    evaluated += 1
                    let maxSide = max(32, Int(Double(longestPixels) * dpi / max(nativeDPI, 1)))
                    do {
                        let data = try MRCPDFWriter.pagePDF(
                            layers: layers, pageSize: pageSize, backgroundJPEGQuality: 0.55, text: text)
                        _ = maxSide
                        if data.count >= bestData.count { continue }
                        guard
                            let reconstructed = MRCComposer.cgImage(
                                from: layers.reconstructed(), width: layers.width, height: layers.height)
                        else { continue }
                        if await accepts(
                            source: image, decoded: reconstructed, classification: classification, text: text,
                            policy: policy, includeOCR: false, sourceLuma: sourceLuma)
                        {
                            bestData = data
                            usedMRC = true
                            usedFallback = false
                        }
                    } catch {
                        continue
                    }
                }
            }
        }

        let duration = ContinuousClock.now - started
        return (
            bestData,
            CompressionResult(
                originalBytes: baseline.count,
                compressedBytes: bestData.count,
                qualityReport: bestReport,
                processingDuration: duration,
                usedMRC: usedMRC,
                usedFallback: usedFallback,
                candidateCount: evaluated,
                selectedCodec: usedMRC ? "mrc-pdf" : "jpeg-pdf"
            ),
            usedMRC
        )
    }

    private static func accepts(
        source: CGImage,
        decoded: CGImage,
        classification: ContentClassification,
        text: RecognizedText?,
        policy: CompressionPolicy,
        includeOCR: Bool,
        sourceLuma: LumaImage?
    ) async -> Bool {
        do {
            let pixelsEqual =
                policy.requirePixelEquality ? RGBAImage.pixelsEqual(source, decoded) : false
            let qualityReport = try await report(
                source: source, decoded: decoded, classification: classification, referenceText: text,
                policy: policy, pixelsEqual: pixelsEqual, includeOCR: includeOCR, sourceLuma: sourceLuma)
            var mutable = qualityReport
            let outcome = QualityGate.evaluate(
                report: &mutable,
                policy: policy,
                isTextLike: includeOCR && classification.isTextLike,
                ocrStatus: includeOCR
                    ? ocrOutcome(qualityReport, isTextLike: classification.isTextLike, policy: policy)
                    : .unsupported)
            return outcome == .passed
        } catch {
            return false
        }
    }

    private static func report(
        source: CGImage,
        decoded: CGImage?,
        classification: ContentClassification,
        referenceText: RecognizedText?,
        policy: CompressionPolicy,
        pixelsEqual: Bool,
        includeOCR: Bool,
        sourceLuma: LumaImage?
    ) async throws -> QualityReport {
        try Task.checkCancellation()
        guard let decoded else {
            return QualityReport(
                globalSSIM: 0, textRegionSSIM: nil, edgeSimilarity: 0, characterErrorRate: nil,
                protectedRegionsValid: false, structuralIntegrityValid: false, outcome: .failed, pixelsEqual: false)
        }
        let maxSide = policy.validationMaxSide
        let referenceLuma = sourceLuma ?? LumaImage.make(from: source, maxSide: maxSide)
        let decodedLuma = LumaImage.make(from: decoded, maxSide: maxSide)
        let ssim: Double
        let edge: Double
        if let referenceLuma, let decodedLuma {
            ssim = SSIMCalculator.score(reference: referenceLuma, distorted: decodedLuma) ?? 0
            edge = EdgeSimilarity.score(reference: referenceLuma, distorted: decodedLuma) ?? 0
        } else {
            ssim = 0
            edge = 0
        }
        let boxes = classification.protectedRegions.map(\.bounds)
        let textSSIM: Double?
        if boxes.isEmpty {
            textSSIM = nil
        } else if let referenceLuma, let decodedLuma {
            textSSIM = SSIMCalculator.regionalScore(
                reference: referenceLuma, distorted: decodedLuma, regions: boxes)
        } else {
            textSSIM = nil
        }
        var cer: Double?
        if includeOCR, classification.isTextLike, !policy.requirePixelEquality {
            let compared = await OCRValidator.compare(
                reference: referenceText, candidateImage: decoded, isTextLike: true, policy: policy)
            cer = compared.cer
        }
        let protectedOK = textSSIM.map { $0 >= policy.minTextSSIM } ?? true
        return QualityReport(
            globalSSIM: ssim,
            textRegionSSIM: textSSIM,
            edgeSimilarity: edge,
            characterErrorRate: cer,
            protectedRegionsValid: protectedOK,
            structuralIntegrityValid: decoded.width == source.width && decoded.height == source.height,
            outcome: .passed,
            pixelsEqual: pixelsEqual
        )
    }

    private static func ocrOutcome(
        _ report: QualityReport, isTextLike: Bool, policy: CompressionPolicy
    ) -> QualityGateOutcome {
        if !isTextLike { return .unsupported }
        if policy.requirePixelEquality { return .unsupported }
        if report.characterErrorRate == nil { return .unavailable }
        if let cer = report.characterErrorRate, cer > policy.maxCharacterErrorRate { return .failed }
        return .passed
    }
}
