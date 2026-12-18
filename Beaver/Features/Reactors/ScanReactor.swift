import AsyncReactor
import BeaverCore
import CoreGraphics
import Foundation
import PDFKit
import SwiftUI

/// One scan under review before it becomes a PDF: its pages in order, the page on screen
/// and the name it will be saved under. Only iOS scans, but nothing here needs UIKit, so the
/// tests run on the Mac as well.
final class ScanReactor: AsyncReactor {
    enum Action {
        /// Pages from the document camera, already cut out and flattened by VisionKit.
        case addCaptures([CGImage])
        /// Replaces a page with a new photo of it, in the same place.
        case retake(id: UUID, with: CGImage)
        /// Photos from the library. Vision looks for the page in each one.
        case addPhotos([URL])
        /// Pages already in a PDF, drawn as they appear so they can be reviewed again.
        case loadPDF(URL)
        /// Asks for a compression mode before writing the PDF.
        case save
        /// Writes the PDF with `mode`; `state.savedURL` says where.
        case confirmSave(CompressionMode)
    }

    enum SyncAction {
        case showPage(UUID?)
        /// Sets the filter of the page on screen.
        case setFilter(ScanFilter)
        /// Gives every page the filter of the page on screen.
        case applyFilterToAll
        case rotate(id: UUID, direction: RotationDirection)
        /// New corners for a page; ignored unless they make a page shape.
        case setQuad(DocumentQuad, id: UUID)
        case move(fromOffsets: IndexSet, toOffset: Int)
        case delete(Set<UUID>)
        /// A new name; an empty one keeps the old name.
        case rename(String)
        /// Whether the saved PDF gets an invisible searchable text layer.
        case setMakeTextSearchable(Bool)
        /// Throws the scan away, photos included.
        case discard
        /// Shows a problem found outside the reactor, such as photos that didn't load.
        case showError(String)
        case didDismissError
        /// Stops a running save. The partly written PDF is removed and no error is shown.
        case cancelSave
        /// Closes the compression popup and leaves the pages unchanged.
        case cancelCompressionChoice
        /// Records the popup choice and closes it, before the PDF is written.
        case acceptCompression(CompressionMode)
    }

    /// Writes reviewed pages as one PDF at a URL, with or without a searchable text layer.
    /// Throws when it fails or the task is cancelled. Tests swap it to control timing.
    typealias PDFWriter = @Sendable (_ pages: [ScanPage], _ url: URL, _ recognizeText: Bool) async throws -> Void

    enum Activity: Equatable {
        case preparing
        case saving
    }

    struct State {
        var pages: [ScanPage] = []
        var currentPageID: UUID?
        var name: String
        var activity: Activity?
        var errorMessage: String?
        /// The PDF, once saved.
        var savedURL: URL?
        /// When true, Vision adds a searchable text layer while saving.
        var makeTextSearchable: Bool = true
        /// Save is waiting for Lossless, Smart, or Maximum.
        var isChoosingCompression: Bool = false
        var compressionChoice: CompressionMode = .adaptive
        /// Compression accepted in the popup; writing starts next.
        var acceptedCompression: CompressionMode?

        var currentIndex: Int? { pages.firstIndex { $0.id == currentPageID } }
        var currentPage: ScanPage? { currentIndex.map { pages[$0] } }
        var canEdit: Bool {
            activity == nil && savedURL == nil && !isChoosingCompression && acceptedCompression == nil
        }
        var canSave: Bool { canEdit && !pages.isEmpty }
        /// Pages that haven't been saved yet are only thrown away after asking.
        var needsDiscardConfirmation: Bool { !pages.isEmpty && savedURL == nil }

        /// Whether Apply to All would change another page.
        var canApplyFilterToAll: Bool {
            guard canEdit, let filter = currentPage?.filter else { return false }
            return pages.contains { $0.filter != filter }
        }

        var isErrorPresented: Bool { errorMessage != nil }
    }

    @Published private(set) var state: State

    private let builder: ScanDocumentBuilder
    private let saveLocationProvider: SaveLocationProviding
    private let defaultName: String
    private let writePDF: PDFWriter
    /// When set, Save writes over this PDF instead of asking for a new scan location.
    private let overwriteURL: URL?
    /// The running save, kept so Cancel can stop it.
    private var saveTask: Task<Bool, Never>?

    init(
        builder: ScanDocumentBuilder = ScanDocumentBuilder(),
        saveLocationProvider: SaveLocationProviding = PlatformSaveLocationService.forScans(),
        date: Date = .now,
        writePDF: PDFWriter? = nil,
        overwriteURL: URL? = nil
    ) {
        self.builder = builder
        self.writePDF =
            writePDF ?? { pages, url, recognizeText in
                try await builder.writePDF(
                    pages, to: url, recognizeText: recognizeText, compression: CompressionPreference.mode)
            }
        self.saveLocationProvider = saveLocationProvider
        self.overwriteURL = overwriteURL
        self.defaultName = ScanFileName.make(prefix: DesignSystem.Scan.namePrefix, date: date)
        self.state = State(
            name: defaultName,
            makeTextSearchable: TextSearchablePreference.isEnabled,
            compressionChoice: CompressionPreference.mode
        )
    }

    func action(_ action: Action) async {
        switch action {
        case .addCaptures(let images):
            await add { builder in await Self.store(images, using: builder) }
        case .addPhotos(let urls):
            await add { builder in await Self.findPages(in: urls, using: builder) }
        case .loadPDF(let url):
            await loadPDF(url)
        case .retake(let id, let image):
            await retake(id, with: image)
        case .save:
            requestSave()
        case .confirmSave(let mode):
            await confirmSave(mode)
        }
    }

    func action(_ action: SyncAction) {
        switch action {
        case .showPage(let id):
            state.currentPageID = id
        case .setFilter(let filter):
            guard state.canEdit, let index = state.currentIndex else { return }
            state.pages[index].filter = filter
        case .applyFilterToAll:
            guard state.canApplyFilterToAll, let filter = state.currentPage?.filter else { return }
            for index in state.pages.indices {
                state.pages[index].filter = filter
            }
        case .rotate(let id, let direction):
            guard state.canEdit, let index = state.pages.firstIndex(where: { $0.id == id }) else { return }
            let rotation = state.pages[index].rotation
            state.pages[index].rotation = direction == .left ? rotation.rotatedLeft : rotation.rotatedRight
        case .setQuad(let quad, let id):
            guard state.canEdit, quad.isConvex,
                let index = state.pages.firstIndex(where: { $0.id == id })
            else { return }
            state.pages[index].quad = quad
        case .move(let offsets, let destination):
            guard state.canEdit else { return }
            state.pages.move(fromOffsets: offsets, toOffset: destination)
        case .delete(let ids):
            delete(ids)
        case .rename(let name):
            if ScanFileName.sanitized(name) != nil {
                state.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case .setMakeTextSearchable(let on):
            state.makeTextSearchable = on
        case .discard:
            guard state.activity == nil else { return }
            builder.discard(state.pages)
            state.pages = []
            state.currentPageID = nil
        case .showError(let message):
            state.errorMessage = message
        case .didDismissError:
            state.errorMessage = nil
        case .cancelSave:
            saveTask?.cancel()
        case .cancelCompressionChoice:
            state.isChoosingCompression = false
            state.acceptedCompression = nil
        case .acceptCompression(let mode):
            guard state.isChoosingCompression else { return }
            CompressionPreference.mode = mode
            state.compressionChoice = mode
            state.acceptedCompression = mode
            state.isChoosingCompression = false
        }
    }

    // MARK: - Adding pages

    private struct Prepared: Sendable {
        var pages: [ScanPage] = []
        var failedCount = 0
    }

    private func add(_ work: @Sendable (ScanDocumentBuilder) async -> Prepared) async {
        guard state.canEdit else { return }
        state.activity = .preparing
        let prepared = await work(builder)
        state.activity = nil
        state.pages.append(contentsOf: prepared.pages)
        if let first = prepared.pages.first {
            state.currentPageID = first.id
        }
        if prepared.failedCount > 0 {
            state.errorMessage = DesignSystem.Scan.pagesFailed(prepared.failedCount)
        }
    }

    @concurrent
    private nonisolated static func store(_ images: [CGImage], using builder: ScanDocumentBuilder) async -> Prepared {
        var prepared = Prepared()
        for image in images {
            if let url = try? builder.store(image) {
                prepared.pages.append(ScanPage(imageURL: url))
            } else {
                prepared.failedCount += 1
            }
        }
        return prepared
    }

    /// Each photo upright by its EXIF orientation, with the page Vision finds in it, or the
    /// whole photo when it finds none.
    @concurrent
    private nonisolated static func findPages(in urls: [URL], using builder: ScanDocumentBuilder) async -> Prepared {
        var prepared = Prepared()
        for url in urls {
            guard let image = builder.loadImage(at: url), let stored = try? builder.store(image) else {
                prepared.failedCount += 1
                continue
            }
            let quad = await DocumentDetector.detect(in: image) ?? .fullImage
            prepared.pages.append(ScanPage(imageURL: stored, quad: quad))
        }
        return prepared
    }

    /// Draws each PDF page as it appears and stores it as an original, uncropped review page.
    private func loadPDF(_ url: URL) async {
        guard state.canEdit else { return }
        state.activity = .preparing
        let prepared = await Self.rasterize(url, using: builder)
        state.activity = nil
        guard !prepared.pages.isEmpty else {
            state.errorMessage = DesignSystem.Pages.unreadable
            return
        }
        state.name = url.deletingPathExtension().lastPathComponent
        state.pages.append(contentsOf: prepared.pages)
        state.currentPageID = prepared.pages.first?.id
        if prepared.failedCount > 0 {
            state.errorMessage = DesignSystem.Scan.pagesFailed(prepared.failedCount)
        }
    }

    @concurrent
    private nonisolated static func rasterize(_ url: URL, using builder: ScanDocumentBuilder) async -> Prepared {
        var prepared = Prepared()
        let exporter = PDFPageExporter()
        guard let document = try? exporter.open(url) else { return prepared }
        for index in 0..<document.pageCount {
            guard
                let page = document.page(at: index),
                let image = PDFPageExporter.render(page),
                let stored = try? builder.store(image)
            else {
                prepared.failedCount += 1
                continue
            }
            prepared.pages.append(ScanPage(imageURL: stored, quad: .fullImage, filter: .original))
        }
        return prepared
    }

    private func retake(_ id: UUID, with image: CGImage) async {
        guard state.canEdit, state.pages.contains(where: { $0.id == id }) else { return }
        state.activity = .preparing
        let prepared = await Self.store([image], using: builder)
        state.activity = nil
        guard let new = prepared.pages.first, let index = state.pages.firstIndex(where: { $0.id == id }) else {
            state.errorMessage = DesignSystem.Scan.pagesFailed(1)
            return
        }
        let old = state.pages[index]
        builder.discard([old])
        state.pages[index].imageURL = new.imageURL
        state.pages[index].quad = .fullImage
        state.pages[index].rotation = .zero
    }

    private func delete(_ ids: Set<UUID>) {
        guard state.canEdit, !ids.isEmpty else { return }
        let removed = state.pages.filter { ids.contains($0.id) }
        let currentIndex = state.currentIndex ?? 0
        builder.discard(removed)
        state.pages.removeAll { ids.contains($0.id) }
        if let current = state.currentPageID, !ids.contains(current) { return }
        // Show the page that moved into the deleted one's place, or the new last page.
        state.currentPageID = state.pages.isEmpty ? nil : state.pages[min(currentIndex, state.pages.count - 1)].id
    }

    // MARK: - Saving

    private func requestSave() {
        guard state.canSave else { return }
        state.compressionChoice = CompressionPreference.mode
        state.isChoosingCompression = true
    }

    private func confirmSave(_ mode: CompressionMode) async {
        if state.acceptedCompression == nil {
            action(.acceptCompression(mode))
        }
        guard state.acceptedCompression != nil else { return }
        state.acceptedCompression = nil
        await save()
    }

    private func save() async {
        guard state.activity == nil, state.savedURL == nil, !state.pages.isEmpty else { return }
        let name = ScanFileName.sanitized(state.name) ?? defaultName
        guard let destination = saveDestination(named: name) else {
            state.errorMessage = DesignSystem.Scan.saveFailed
            return
        }
        let writeURL = overwriteURL == nil ? destination.url : temporarySaveURL(beside: destination.url)
        state.activity = .saving
        let pages = state.pages
        let recognizeText = state.makeTextSearchable
        let writePDF = writePDF
        let task = Task { await Self.write(pages, to: writeURL, recognizeText: recognizeText, using: writePDF) }
        saveTask = task
        let isWritten = await task.value
        saveTask = nil
        state.activity = nil
        if isWritten {
            if overwriteURL != nil {
                do {
                    try Self.replaceSavedPDF(
                        at: writeURL, onto: destination.url, removing: destination.replacedURL)
                } catch {
                    try? FileManager.default.removeItem(at: writeURL)
                    state.errorMessage = DesignSystem.Scan.saveFailed
                    return
                }
            }
            builder.discard(pages)
            state.savedURL = destination.url
        } else if !task.isCancelled {
            state.errorMessage = DesignSystem.Scan.saveFailed
        }
    }

    /// Where this save goes. A new scan asks the save location; an edit stays in the same folder.
    private func saveDestination(named name: String) -> (url: URL, replacedURL: URL?)? {
        if let overwriteURL {
            let folder = overwriteURL.deletingLastPathComponent()
            let destination = folder.appendingPathComponent("\(name).pdf")
            if destination.standardizedFileURL != overwriteURL.standardizedFileURL,
                FileManager.default.fileExists(atPath: destination.path)
            {
                return nil
            }
            return (destination, overwriteURL)
        }
        guard
            let url = saveLocationProvider.saveLocation(
                defaultName: "\(name).pdf", prompt: DesignSystem.Scan.save)
        else { return nil }
        return (url, nil)
    }

    /// A hidden temp file in the same folder, so a failed overwrite never touches the original.
    private func temporarySaveURL(beside destination: URL) -> URL {
        destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).saving.pdf")
    }

    /// Puts the newly written PDF at `destination`, then removes the previous file when the name changed.
    private static func replaceSavedPDF(at temporary: URL, onto destination: URL, removing original: URL?) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: destination)
        }
        if let original, original.standardizedFileURL != destination.standardizedFileURL {
            try? fileManager.removeItem(at: original)
        }
    }

    @concurrent
    private nonisolated static func write(
        _ pages: [ScanPage],
        to url: URL,
        recognizeText: Bool,
        using writePDF: PDFWriter
    ) async -> Bool {
        do {
            try await writePDF(pages, url, recognizeText)
            return true
        } catch {
            try? FileManager.default.removeItem(at: url)
            return false
        }
    }
}
