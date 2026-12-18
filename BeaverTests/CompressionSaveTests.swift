import BeaverCore
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import Beaver
@testable import BeaverCore

@MainActor
struct CompressionSaveTests {
    @Test func convertAsksForCompressionBeforeTheSavePanel() async {
        let panels = MockSaveLocationProvider()
        panels.saveURL = URL(fileURLWithPath: "/tmp/beaver-tests/converted.pdf")
        let export = MockExportService()
        let images = MockImageService()
        images.thumbnailsByURL[TestFixtures.samplePNG] = TestImages.solid(width: 4, height: 4)
        let reactor = BeaverReactor(saveLocationProvider: panels, imageService: images, exportService: export)
        await reactor.action(.addFiles([TestFixtures.samplePNG]))

        await reactor.action(.perform(.convert))

        #expect(reactor.state.compressionPrompt?.selected == CompressionPreference.mode)
        #expect(export.calls.isEmpty)
        #expect(panels.requestedNames.isEmpty)
        #expect(!reactor.state.canEdit)
    }

    @Test func cancellingTheCompressionPopupLeavesConvertUnstarted() async {
        let panels = MockSaveLocationProvider()
        panels.saveURL = URL(fileURLWithPath: "/tmp/beaver-tests/converted.pdf")
        let export = MockExportService()
        let images = MockImageService()
        images.thumbnailsByURL[TestFixtures.samplePNG] = TestImages.solid(width: 4, height: 4)
        let reactor = BeaverReactor(saveLocationProvider: panels, imageService: images, exportService: export)
        await reactor.action(.addFiles([TestFixtures.samplePNG]))
        await reactor.action(.perform(.convert))

        reactor.action(.cancelCompression)

        #expect(reactor.state.compressionPrompt == nil)
        #expect(export.calls.isEmpty)
        #expect(panels.requestedNames.isEmpty)
        #expect(reactor.state.canEdit)
        #expect(reactor.state.items.count == 1)
    }

    @Test func confirmingCompressionPersistsTheModeAndConverts() async {
        let previous = CompressionPreference.mode
        defer { CompressionPreference.mode = previous }
        let destination = URL(fileURLWithPath: "/tmp/beaver-tests/converted.pdf")
        let panels = MockSaveLocationProvider()
        panels.saveURL = destination
        let export = MockExportService()
        let images = MockImageService()
        images.thumbnailsByURL[TestFixtures.samplePNG] = TestImages.solid(width: 4, height: 4)
        let reactor = BeaverReactor(saveLocationProvider: panels, imageService: images, exportService: export)
        await reactor.action(.addFiles([TestFixtures.samplePNG]))
        await reactor.action(.perform(.convert))

        reactor.action(.acceptCompression(.lossless))
        await reactor.action(.confirmCompression(.lossless))

        #expect(CompressionPreference.mode == .lossless)
        #expect(
            export.calls == [
                .convert(urls: [TestFixtures.samplePNG], rotations: [.zero], destination: destination)
            ])
    }

    @Test func scanSaveAsksForCompressionAndCancelKeepsThePages() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "CompressionSaveTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let saveLocation = MockSaveLocationProvider()
        let reactor = ScanReactor(
            builder: ScanDocumentBuilder(directory: directory), saveLocationProvider: saveLocation)
        await reactor.action(.addCaptures([ScanImages.make(width: 80, height: 100, background: ScanImages.grey(0.9))]))

        await reactor.action(.save)

        #expect(reactor.state.isChoosingCompression)
        #expect(reactor.state.compressionChoice == CompressionPreference.mode)
        #expect(saveLocation.requestedNames.isEmpty)

        reactor.action(.cancelCompressionChoice)

        #expect(!reactor.state.isChoosingCompression)
        #expect(reactor.state.pages.count == 1)
        #expect(reactor.state.canSave)
        reactor.action(.discard)
    }

    @Test func compressPDFAsksBeforeSavingAndLeavesTheWorkspaceEmpty() async {
        let folders = MockSaveLocationProvider()
        let reactor = BeaverReactor(documentSaveLocationProvider: folders) { _, _ in Data() }

        await reactor.action(.chooseCompressPDF)

        #expect(reactor.state.fileImport == .compressPDF)
        #expect(reactor.state.fileImport?.allowedContentTypes == [.pdf])
        #expect(reactor.state.fileImport?.allowsMultipleSelection == false)
        #expect(reactor.state.isFileImporterPresented)

        await reactor.action(.didImportFiles([TestFixtures.samplePDF]))

        #expect(reactor.state.items.isEmpty)
        #expect(reactor.state.compressionPrompt?.sourcePDF == TestFixtures.samplePDF)
        #expect(reactor.state.compressionPrompt?.selected == CompressionPreference.mode)
        #expect(folders.requestedNames.isEmpty)
        #expect(reactor.state.fileImport == nil)
        #expect(!reactor.state.canEdit)
    }

    @Test func cancellingCompressPDFWritesNothing() async {
        let folders = MockSaveLocationProvider()
        folders.saveURL = URL(fileURLWithPath: "/tmp/beaver-tests/should-not-be-written.pdf")
        let reactor = BeaverReactor(documentSaveLocationProvider: folders) { _, _ in
            Issue.record("Compression ran after cancel")
            return Data()
        }
        await reactor.action(.chooseCompressPDF)
        await reactor.action(.didImportFiles([TestFixtures.samplePDF]))

        reactor.action(.cancelCompression)

        #expect(reactor.state.compressionPrompt == nil)
        #expect(reactor.state.items.isEmpty)
        #expect(folders.requestedNames.isEmpty)
        #expect(reactor.state.exportAlert == nil)
        #expect(reactor.state.canEdit)
    }

    @Test func confirmingCompressPDFSavesTheSourceName() async throws {
        let previous = CompressionPreference.mode
        defer { CompressionPreference.mode = previous }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(
            "compress-pdf-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: destination) }
        let folders = MockSaveLocationProvider()
        folders.saveURL = destination
        let pdf = Data("%PDF-1.4\n".utf8)
        let reactor = BeaverReactor(documentSaveLocationProvider: folders) { url, mode in
            #expect(url == TestFixtures.samplePDF)
            #expect(mode == .lossless)
            return pdf
        }
        await reactor.action(.chooseCompressPDF)
        await reactor.action(.didImportFiles([TestFixtures.samplePDF]))

        reactor.action(.acceptCompression(.lossless))
        await reactor.action(.confirmCompression(.lossless))

        #expect(folders.requestedNames == [TestFixtures.samplePDF.lastPathComponent])
        #expect(reactor.state.items.isEmpty)
        #expect(reactor.state.exportAlert?.isSuccess == true)
        #expect(reactor.state.exportAlert?.output == destination)
        #expect(try Data(contentsOf: destination) == pdf)
    }
}

struct CompressionSpeedTests {
    private func photoLike(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in stride(from: 0, to: height, by: 8) {
            for x in stride(from: 0, to: width, by: 8) {
                context.setFillColor(
                    CGColor(
                        red: CGFloat((x * 13 + y * 7) % 255) / 255,
                        green: CGFloat((x * 3 + y * 11) % 255) / 255,
                        blue: CGFloat((x * 17 + y * 5) % 255) / 255,
                        alpha: 1))
                context.fill(CGRect(x: x, y: y, width: 8, height: 8))
            }
        }
        return context.makeImage()!
    }

    private func writeJPEG(_ image: CGImage) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("beaver-speed-\(UUID().uuidString).jpg")
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    @Test func downsampledScoresRankASharpJPEGAboveADamagedOne() throws {
        let image = photoLike(width: 640, height: 480)
        let sharpData = try #require(ImageIOEncoder.encode(image, format: .jpeg, quality: 0.9))
        let damagedData = try #require(ImageIOEncoder.encode(image, format: .jpeg, quality: 0.2))
        let sharp = try #require(ImageIOEncoder.decode(sharpData))
        let damaged = try #require(ImageIOEncoder.decode(damagedData))
        let sharpSSIM = try #require(
            SSIMCalculator.score(reference: image, distorted: sharp, maxSide: 1024))
        let damagedSSIM = try #require(
            SSIMCalculator.score(reference: image, distorted: damaged, maxSide: 1024))
        let sharpEdge = try #require(
            EdgeSimilarity.score(reference: image, distorted: sharp, maxSide: 1024))
        let damagedEdge = try #require(
            EdgeSimilarity.score(reference: image, distorted: damaged, maxSide: 1024))
        #expect(sharpSSIM > damagedSSIM)
        #expect(sharpEdge > damagedEdge)
    }

    @Test func adaptiveConvertOfALargeImageFinishesWithinBudget() async throws {
        let url = try writeJPEG(photoLike(width: 1600, height: 1200))
        defer { try? FileManager.default.removeItem(at: url) }
        let started = ContinuousClock.now
        let result = await ImageService().convertImagesToPDF(
            imageUrls: [url], rotations: [.zero], recognizeText: false, compression: .adaptive)
        let elapsed = ContinuousClock.now - started
        #expect(result.document?.pageCount == 1)
        #expect(elapsed < .seconds(8))
    }
}
