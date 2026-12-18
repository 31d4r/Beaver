import BeaverCore
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Beaver

/// Reviewing a scan: pages in order, filters, corners, and saving one PDF.
@MainActor
struct ScanReactorTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "ScanReactorTests-\(UUID().uuidString)")
    private let saveLocation = MockSaveLocationProvider()

    private func makeReactor(date: Date = Date(timeIntervalSince1970: 0)) -> ScanReactor {
        ScanReactor(builder: ScanDocumentBuilder(directory: directory), saveLocationProvider: saveLocation, date: date)
    }

    private func page(_ value: Double = 0.9) -> CGImage {
        ScanImages.make(width: 300, height: 400, background: ScanImages.grey(value))
    }

    private func storedFiles() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    private func save(_ reactor: ScanReactor) async {
        await reactor.action(.save)
        await reactor.action(.confirmSave(CompressionPreference.mode))
    }

    @Test func capturesBecomeEnhancedPagesInOrder() async {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page(), page(), page()]))

        #expect(reactor.state.pages.count == 3)
        #expect(reactor.state.pages.allSatisfy { $0.filter == .enhanced && $0.quad == .fullImage })
        #expect(reactor.state.currentPageID == reactor.state.pages.first?.id)
        #expect(storedFiles().count == 3)
        #expect(reactor.state.activity == nil)

        await reactor.action(.addCaptures([page()]))
        #expect(reactor.state.currentPageID == reactor.state.pages.last?.id)
        reactor.action(.discard)
    }

    @Test func theNameIsScanAndTheMinute() {
        let date = ISO8601DateFormatter().date(from: "2026-11-04T16:05:00Z")!
        let reactor = ScanReactor(
            builder: ScanDocumentBuilder(directory: directory),
            saveLocationProvider: saveLocation,
            date: date
        )
        let expected = ScanFileName.make(prefix: "Scan", date: date)
        #expect(reactor.state.name == expected)

        reactor.action(.rename("   "))
        #expect(reactor.state.name == expected)
        reactor.action(.rename(" Receipts "))
        #expect(reactor.state.name == "Receipts")
    }

    @Test func onlyUnsavedPagesAskBeforeTheyAreThrownAway() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        saveLocation.saveURL = output.appendingPathComponent("Saved.pdf")
        let reactor = makeReactor()
        #expect(!reactor.state.needsDiscardConfirmation)

        await reactor.action(.addCaptures([page()]))
        #expect(reactor.state.needsDiscardConfirmation)

        await save(reactor)
        #expect(reactor.state.savedURL != nil)
        #expect(!reactor.state.needsDiscardConfirmation)
    }

    @Test func aFilterAppliesToOnePageOrAll() async {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page(), page()]))
        #expect(!reactor.state.canApplyFilterToAll)

        reactor.action(.setFilter(.blackAndWhite))
        #expect(reactor.state.pages.map(\.filter) == [.blackAndWhite, .enhanced])
        #expect(reactor.state.canApplyFilterToAll)

        reactor.action(.applyFilterToAll)
        #expect(reactor.state.pages.map(\.filter) == [.blackAndWhite, .blackAndWhite])
        #expect(!reactor.state.canApplyFilterToAll)
        reactor.action(.discard)
    }

    @Test func rotatesAndReordersPages() async throws {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page(), page(), page()]))
        let ids = reactor.state.pages.map(\.id)

        reactor.action(.rotate(id: ids[1], direction: .right))
        reactor.action(.rotate(id: ids[1], direction: .right))
        #expect(reactor.state.pages[1].rotation == .oneEighty)
        reactor.action(.rotate(id: ids[0], direction: .left))
        #expect(reactor.state.pages[0].rotation == .twoSeventy)

        reactor.action(.move(fromOffsets: IndexSet(integer: 2), toOffset: 0))
        #expect(reactor.state.pages.map(\.id) == [ids[2], ids[0], ids[1]])
        reactor.action(.discard)
    }

    @Test func onlyAPageShapeIsAcceptedAsCorners() async throws {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page()]))
        let id = try #require(reactor.state.pages.first?.id)

        let crossed = DocumentQuad.fullImage.moving(.topLeft, to: CGPoint(x: 1, y: 0))
        reactor.action(.setQuad(crossed, id: id))
        #expect(reactor.state.pages[0].quad == .fullImage)

        let inset = DocumentQuad.fullImage.moving(.topLeft, to: CGPoint(x: 0.1, y: 0.9))
        reactor.action(.setQuad(inset, id: id))
        #expect(reactor.state.pages[0].quad == inset)
        reactor.action(.discard)
    }

    @Test func deletingShowsTheNextPageAndRemovesThePhoto() async {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page(), page(), page()]))
        let ids = reactor.state.pages.map(\.id)

        reactor.action(.showPage(ids[1]))
        reactor.action(.delete([ids[1]]))
        #expect(reactor.state.pages.map(\.id) == [ids[0], ids[2]])
        #expect(reactor.state.currentPageID == ids[2])
        #expect(storedFiles().count == 2)

        reactor.action(.delete([ids[2]]))
        #expect(reactor.state.currentPageID == ids[0])
        reactor.action(.delete([ids[0]]))
        #expect(reactor.state.currentPageID == nil)
        #expect(!reactor.state.canSave)
        #expect(storedFiles().isEmpty)
    }

    @Test func retakeKeepsThePlaceAndTheFilter() async throws {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page(), page()]))
        let id = reactor.state.pages[1].id
        let oldURL = reactor.state.pages[1].imageURL
        reactor.action(.showPage(id))
        reactor.action(.setFilter(.grayscale))
        reactor.action(.rotate(id: id, direction: .right))

        await reactor.action(.retake(id: id, with: page(0.5)))
        #expect(reactor.state.pages[1].id == id)
        #expect(reactor.state.pages[1].imageURL != oldURL)
        #expect(reactor.state.pages[1].filter == .grayscale)
        #expect(reactor.state.pages[1].rotation == .zero)
        #expect(!FileManager.default.fileExists(atPath: oldURL.path))
        reactor.action(.discard)
    }

    @Test func photosWithoutAPageUseTheWholePhoto() async throws {
        let reactor = makeReactor()
        let photos = directory.appendingPathComponent("Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let photo = photos.appendingPathComponent("photo.png")
        let destination = try #require(
            CGImageDestinationCreateWithURL(photo as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, page(0.5), nil)
        #expect(CGImageDestinationFinalize(destination))
        let missing = photos.appendingPathComponent("missing.jpg")

        await reactor.action(.addPhotos([photo, missing]))
        #expect(reactor.state.pages.count == 1)
        #expect(reactor.state.pages.first?.quad == .fullImage)
        #expect(reactor.state.errorMessage == DesignSystem.Scan.pagesFailed(1))
        reactor.action(.didDismissError)
        #expect(reactor.state.errorMessage == nil)
        reactor.action(.discard)
    }

    @Test func savesOnePDFUnderTheNameAndCleansUp() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        saveLocation.saveURL = output.appendingPathComponent("Receipts.pdf")
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page(), page()]))
        reactor.action(.rename("Receipts"))

        await save(reactor)
        let url = try #require(reactor.state.savedURL)
        #expect(saveLocation.requestedNames == ["Receipts.pdf"])
        #expect(CGPDFDocument(url as CFURL)?.numberOfPages == 2)
        #expect(storedFiles() == ["out"])
        #expect(!reactor.state.canEdit)
    }

    @Test func cancellingTheSaveKeepsThePagesRemovesThePartialPDFAndShowsNoError() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let destination = output.appendingPathComponent("Scan.pdf")
        saveLocation.saveURL = destination
        // Leaves a partial file, then waits until the save is cancelled.
        let reactor = ScanReactor(
            builder: ScanDocumentBuilder(directory: directory),
            saveLocationProvider: saveLocation,
            date: Date(timeIntervalSince1970: 0),
            writePDF: { _, url, _ in
                try Data("partial".utf8).write(to: url)
                try await Task.sleep(for: .seconds(60))
            }
        )
        await reactor.action(.addCaptures([page(), page()]))

        await reactor.action(.save)
        let running = Task { await reactor.action(.confirmSave(CompressionPreference.mode)) }
        while reactor.state.activity != .saving {
            await Task.yield()
        }
        reactor.action(.cancelSave)
        await running.value

        #expect(reactor.state.activity == nil)
        #expect(reactor.state.errorMessage == nil)
        #expect(reactor.state.savedURL == nil)
        #expect(reactor.state.pages.count == 2)
        #expect(reactor.state.canSave)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func cancelWithoutASaveDoesNothing() async {
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page()]))

        reactor.action(.cancelSave)

        #expect(reactor.state.activity == nil)
        #expect(reactor.state.errorMessage == nil)
        #expect(reactor.state.pages.count == 1)
        reactor.action(.discard)
    }

    @Test func aFailedSaveKeepsThePages() async {
        saveLocation.saveURL = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/Scan.pdf")
        let reactor = makeReactor()
        await reactor.action(.addCaptures([page()]))

        await save(reactor)
        #expect(reactor.state.savedURL == nil)
        #expect(reactor.state.errorMessage == DesignSystem.Scan.saveFailed)
        #expect(reactor.state.pages.count == 1)
        #expect(reactor.state.needsDiscardConfirmation)
        #expect(reactor.state.canSave)
        reactor.action(.discard)
    }

    @Test func loadingAPDFMakesOriginalFullImagePages() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pdf = output.appendingPathComponent("Invoice.pdf")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        let expectedPages = try #require(CGPDFDocument(pdf as CFURL)?.numberOfPages)

        let reactor = makeReactor()
        await reactor.action(.loadPDF(pdf))

        #expect(reactor.state.pages.count == expectedPages)
        #expect(reactor.state.pages.allSatisfy { $0.filter == .original && $0.quad == .fullImage })
        #expect(reactor.state.name == "Invoice")
        #expect(reactor.state.currentPageID == reactor.state.pages.first?.id)
        #expect(reactor.state.activity == nil)
        #expect(reactor.state.errorMessage == nil)
        reactor.action(.discard)
    }

    @Test func loadingAnUnreadablePDFShowsAnError() async {
        let reactor = makeReactor()
        let missing = directory.appendingPathComponent("missing.pdf")

        await reactor.action(.loadPDF(missing))

        #expect(reactor.state.pages.isEmpty)
        #expect(reactor.state.errorMessage != nil)
        #expect(reactor.state.activity == nil)
        #expect(!reactor.state.canSave)
    }

    @Test func overwriteSaveReplacesTheSamePDF() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pdf = output.appendingPathComponent("Invoice.pdf")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        let original = try Data(contentsOf: pdf)
        let reactor = ScanReactor(
            builder: ScanDocumentBuilder(directory: directory),
            saveLocationProvider: saveLocation,
            date: Date(timeIntervalSince1970: 0),
            overwriteURL: pdf
        )
        await reactor.action(.loadPDF(pdf))
        reactor.action(.setFilter(.blackAndWhite))

        await save(reactor)

        #expect(reactor.state.savedURL == pdf)
        #expect(saveLocation.requestedNames.isEmpty)
        #expect(FileManager.default.fileExists(atPath: pdf.path))
        #expect(try Data(contentsOf: pdf) != original)
        #expect(CGPDFDocument(pdf as CFURL)?.numberOfPages == 2)
        #expect(!reactor.state.canEdit)
    }

    @Test func overwriteSaveRenamesThePDFInTheSameFolder() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pdf = output.appendingPathComponent("Invoice.pdf")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        let renamed = output.appendingPathComponent("Receipts.pdf")
        let reactor = ScanReactor(
            builder: ScanDocumentBuilder(directory: directory),
            saveLocationProvider: saveLocation,
            date: Date(timeIntervalSince1970: 0),
            overwriteURL: pdf
        )
        await reactor.action(.loadPDF(pdf))
        reactor.action(.rename("Receipts"))

        await save(reactor)

        #expect(reactor.state.savedURL == renamed)
        #expect(FileManager.default.fileExists(atPath: renamed.path))
        #expect(!FileManager.default.fileExists(atPath: pdf.path))
        #expect(CGPDFDocument(renamed as CFURL)?.numberOfPages == 2)
    }

    @Test func aFailedOverwriteKeepsTheOriginalPDF() async throws {
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pdf = output.appendingPathComponent("Invoice.pdf")
        try FileManager.default.copyItem(at: TestFixtures.samplePDF, to: pdf)
        let original = try Data(contentsOf: pdf)
        let reactor = ScanReactor(
            builder: ScanDocumentBuilder(directory: directory),
            saveLocationProvider: saveLocation,
            date: Date(timeIntervalSince1970: 0),
            writePDF: { _, _, _ in
                throw CocoaError(.fileWriteUnknown)
            },
            overwriteURL: pdf
        )
        await reactor.action(.loadPDF(pdf))

        await save(reactor)

        #expect(reactor.state.savedURL == nil)
        #expect(reactor.state.errorMessage == DesignSystem.Scan.saveFailed)
        #expect(reactor.state.pages.count == 2)
        #expect(try Data(contentsOf: pdf) == original)
        #expect(reactor.state.canSave)
        reactor.action(.discard)
    }
}

/// A saved scan joins the workspace and the banner offers to share it.
@MainActor
struct AddScanTests {
    @Test func aSavedScanIsAddedAndOffered() async {
        let reactor = BeaverReactor(
            saveLocationProvider: MockSaveLocationProvider(),
            imageService: MockImageService(),
            exportService: MockExportService(result: .cancelled)
        )
        await reactor.action(.addScan(TestFixtures.samplePDF))

        #expect(reactor.state.items.map(\.url) == [TestFixtures.samplePDF])
        #expect(reactor.state.exportAlert?.isSuccess == true)
        #expect(reactor.state.exportAlert?.output == TestFixtures.samplePDF)
        #expect(reactor.state.exportToAdd == nil)
    }
}
