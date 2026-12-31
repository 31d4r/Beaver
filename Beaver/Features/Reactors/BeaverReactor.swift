import AsyncReactor
import BeaverCore
import CoreGraphics
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// The state of Beaver's single window: one ordered list of PDFs and images, a Finder-style
/// selection, and undo for every change to the list.
final class BeaverReactor: AsyncReactor {
    enum Action {
        /// Shows the file importer for PDFs and images.
        case chooseFiles
        /// Shows the file importer for one PDF to compress and save as a smaller copy.
        case chooseCompressPDF
        /// Adds PDFs and images in the given order, skipping ones already listed.
        case addFiles([URL])
        /// Adds files the Share Extension copied into the App Group inbox.
        case importSharedInbox
        /// Runs Merge, Split, Convert or Combine on `ids`, or on the targets when `ids` is nil.
        /// Merge, Convert and Combine ask where to save one PDF; Split asks for a folder.
        case perform(DocumentAction, ids: Set<UUID>? = nil)
        /// Saves pages (zero-based) of one PDF as a new PDF or as images; `nil` means every page.
        /// From the page view, the view closes first and the export starts in `didDismissPages`,
        /// so the save panel and the result appear on the window.
        case exportPages(id: UUID, pages: [Int]?, format: PageExportFormat)
        /// The page view finished closing: runs an export it asked for.
        case didDismissPages

        /// Asks before Remove All; runs immediately when the list is empty.
        case requestRemoveAll
        case confirmRemoveAll
        /// Adds the PDF the last export saved to the list, when it isn't listed yet.
        case addExportToWorkspace
        /// Adds a scan just saved as a PDF and offers to share it.
        case addScan(URL)

        /// The user picked files or a folder in the importer for `state.fileImport`.
        case didImportFiles([URL])
        case didFailFileImport(String)

        case showAlert(
            message: String,
            success: Bool
        )
        /// Reads text from an image (or the first page of a PDF) for Copy / Recognized Text.
        case recognizeText(id: UUID)
        /// Writes the pending Convert after the Save popup picks a compression mode.
        case confirmCompression(CompressionMode)
    }

    enum SyncAction {
        /// Replaces the PDFs in the list (images stay), e.g. for previews and tests.
        case setPDFs([PDFItem])
        case didDismissAlert
        /// Stops the running export or import. An export saves nothing unless writing had
        /// already begun; a file written before Cancel took effect is kept and gets the usual
        /// saved banner. An import adds nothing and deletes the copies Beaver made for it.
        case cancelExport
        case didCancelRemoveAll
        /// The file importer opened or closed. When it closes after files were picked but
        /// before it hands them over (it may still be downloading them), the import already
        /// shows as busy.
        case didChangeFileImporterPresented(Bool)
        /// The person closed the file importer without picking anything.
        case didCancelFileImport

        case select(UUID, SelectionModifier)
        case selectAll
        case deselectAll
        /// Moves the keyboard focus by `offset` items; ⇧ extends the selection.
        case moveFocus(offset: Int, extending: Bool)

        /// List changes are synchronous so a click, drop or key press applies at once,
        /// and each one can be undone. All are ignored while an export runs.
        case move(id: UUID, to: Int)
        case remove(Set<UUID>)
        case rotate(id: UUID, direction: RotationDirection)
        /// Turns the selected files. Does nothing when nothing is selected.
        case rotateSelection(RotationDirection)
        /// Turns every file, whatever is selected.
        case rotateAll(RotationDirection)
        /// Turns single pages (zero-based) of one PDF on top of its file rotation.
        case rotatePages(id: UUID, pages: [Int], direction: RotationDirection)
        /// Turns every page of one PDF, from the page view.
        case rotateAllPages(id: UUID, direction: RotationDirection)
        /// Opens the page view for one PDF.
        case showPages(id: UUID)
        case didChangePagesPresented(Bool)
        /// Opens Quick Look for the focused or first selected file, or closes it.
        case toggleQuickLook
        case didChangeQuickLook(URL?)
        /// Shows the page view for a PDF, or Quick Look for an image.
        case open(id: UUID)
        case undo
        case redo
        case dismissRecognizedText
        /// Closes the Convert compression popup and leaves the list unchanged.
        case cancelCompression
        /// Records the popup choice and closes it, before the save panel opens.
        case acceptCompression(CompressionMode)
    }

    /// Pages to save from one or more PDFs, and what to save them as.
    struct PageExportRequest: Equatable, Sendable {
        let sources: [PageExportSource]
        let format: PageExportFormat
    }

    /// Convert, or Compress PDF, is waiting for a compression choice.
    /// `ids` is the same set `perform` received. `sourcePDF` is set for Compress PDF.
    struct CompressionPrompt: Equatable, Sendable {
        let ids: Set<UUID>?
        var selected: CompressionMode
        var sourcePDF: URL? = nil
    }

    /// The modifier keys held during a click.
    enum SelectionModifier: Sendable {
        case none
        case command
        case shift
    }

    /// What a change to the list was, for "Undo …" and "Redo …" menu titles.
    enum Edit: Equatable, Sendable {
        case add
        case remove
        case removeAll
        case move
        case rotate
        case rotateAll
        case rotatePages
        case rotateAllPages

        var title: String {
            switch self {
            case .add: return DesignSystem.Commands.addEditName
            case .remove: return DesignSystem.Commands.removeEditName
            case .removeAll: return DesignSystem.Commands.removeAllEditName
            case .move: return DesignSystem.Commands.moveEditName
            case .rotate: return DesignSystem.Commands.rotateEditName
            case .rotateAll: return DesignSystem.Commands.rotateAllEditName
            case .rotatePages: return DesignSystem.Commands.rotatePagesEditName
            case .rotateAllPages: return DesignSystem.Commands.rotateAllPagesEditName
            }
        }
    }

    /// Long-running work in progress. While set, the list can't change and exports are ignored.
    enum Activity: Equatable {
        /// Reading files being added: the file importer, a drop, picked photos or a scan.
        case importing
        case merging
        case splitting
        case converting
        case combining
        case exportingPages
        case exportingImages
        /// Redrawing a PDF and writing the smaller copy into Beaver's folder.
        case compressing

        var title: String {
            switch self {
            case .importing: return DesignSystem.Progress.addingFiles
            case .merging: return DesignSystem.Progress.merging
            case .splitting: return DesignSystem.Progress.splitting
            case .converting: return DesignSystem.Progress.converting
            case .combining: return DesignSystem.Progress.combining
            case .exportingPages: return DesignSystem.Progress.exportingPages
            case .exportingImages: return DesignSystem.Progress.exportingImages
            case .compressing: return DesignSystem.Progress.compressing
            }
        }
    }

    struct State {
        var items: [WorkspaceItem] = []
        var selection = ItemSelection<UUID>()
        var exportAlert: ExportAlert?
        var activity: Activity?
        /// 0…1 while Compress PDF reports page progress. `nil` keeps an indeterminate spinner.
        var activityProgress: Double?
        var isConfirmingRemoveAll = false
        /// What the file importer is for. Kept after dismissal so a late completion still applies.
        var fileImport: FileImportRequest?
        var isFileImporterPresented = false
        /// The file importer closed and the import shows as busy, but its files haven't arrived yet.
        var isAwaitingImportedFiles = false
        var history = UndoHistory<[WorkspaceItem], Edit>()
        /// The PDF whose page view is open.
        var pagesPDFID: UUID?
        /// The file shown in Quick Look.
        var quickLookURL: URL?
        /// Text Vision read from a file, shown in a sheet.
        var recognizedText: RecognizedTextSheet.Content?
        /// An export the page view asked for, run once the view has closed.
        var pendingPageExport: PageExportRequest?

        var pdfs: [PDFItem] { items.pdfs }
        var images: [ImageItem] { items.images }
        var isEmpty: Bool { items.isEmpty }
        var hasSelection: Bool { !selection.isEmpty }

        /// What toolbar and menu actions work on: the selection, or everything when nothing is selected.
        var targets: [WorkspaceItem] { items.targets(selection: selection.ids) }

        var selectedItems: [WorkspaceItem] { items.filter { selection.contains($0.id) } }

        var isPagesPresented: Bool { pagesPDFID != nil }

        var pagesPDF: PDFItem? {
            pagesPDFID.flatMap { id in pdfs.first { $0.id == id } }
        }

        /// Convert is waiting for Lossless, Smart, or Maximum.
        var compressionPrompt: CompressionPrompt?
        /// Convert choice accepted in the popup; the save panel runs next.
        var acceptedCompression: CompressionPrompt?

        var isIdle: Bool {
            activity == nil && !isConfirmingRemoveAll && compressionPrompt == nil
                && acceptedCompression == nil
        }

        /// Whether the list can be changed from the main window right now.
        var canEdit: Bool { isIdle && pagesPDFID == nil }

        /// Whether Rotate Left/Right (the selection) and Rotate All have anything to turn.
        var canRotateSelection: Bool { canEdit && hasSelection }
        var canRotateAll: Bool { canEdit && !items.isEmpty }
        var canRemoveSelection: Bool { canEdit && hasSelection }
        var canRemoveAll: Bool { canEdit && !items.isEmpty }

        var canUndo: Bool { activity == nil && history.canUndo }
        var canRedo: Bool { activity == nil && history.canRedo }

        /// The files an action works on: `ids` when given and not empty, else the targets.
        func targets(for ids: Set<UUID>?) -> [WorkspaceItem] {
            guard let ids, !ids.isEmpty else { return targets }
            return items.filter { ids.contains($0.id) }
        }

        /// Whether `action` can run on `ids` (or the targets) right now, and if not, why.
        func availability(of action: DocumentAction, ids: Set<UUID>? = nil) -> DocumentAction.Availability {
            let isSelection = (ids?.isEmpty == false) || hasSelection
            return action.availability(for: targets(for: ids), selection: isSelection, isBusy: !canEdit)
        }

        /// Whether the workspace holds both PDFs and images, so Combine is worth showing.
        /// The single PDF the last export saved, when it can be added to the list: exports never
        /// add their output themselves, and Split's folder of pages is never offered.
        var exportToAdd: URL? {
            guard canEdit, let alert = exportAlert, alert.isSuccess, let output = alert.output,
                !output.hasDirectoryPath, output.pathExtension.lowercased() == "pdf"
            else { return nil }
            let listed = Set(items.map { $0.url.standardizedFileURL })
            return listed.contains(output.standardizedFileURL) ? nil : output
        }

        var hasBothKinds: Bool {
            items.contains { $0.kind == .pdf } && items.contains { $0.kind == .image }
        }

        /// Whether Remove All would throw away rotations the user made.
        var hasDiscardableRotations: Bool { items.contains(where: \.isRotated) }
    }

    @Published private(set) var state: State

    /// Reads one PDF and returns compressed PDF bytes. Tests pass a stand-in.
    typealias PDFCompressor =
        @Sendable (URL, CompressionMode, (@Sendable (Double) -> Void)?) async throws -> Data

    private let saveLocationProvider: SaveLocationProviding
    /// Where Compress PDF writes: the save panel on the Mac, Beaver's Documents folder on iOS.
    private let documentSaveLocationProvider: SaveLocationProviding
    private let imageService: ImageServiceProtocol
    private let exportService: ExportServiceProtocol
    private let compressPDFFile: PDFCompressor
    private let sharedInbox: SharedInbox?
    private let securityScopedAccess = SecurityScopedAccess()
    /// The running export, kept so Cancel can stop it.
    private var exportTask: Task<ExportAlert, Never>?
    /// The running import, kept so Cancel can stop it.
    private var importTask: Task<[URL: LoadedImage], Never>?
    /// When the file importer closed with files picked, to log how long they took to arrive.
    private var importerClosedAt: ContinuousClock.Instant?
    /// Timings only, never file names: where an import spends its time on a device.
    private static let importLog = Logger(subsystem: "com.eldartutnjic.PDFHub", category: "Import")

    init(
        saveLocationProvider: SaveLocationProviding = PlatformSaveLocationService(),
        documentSaveLocationProvider: SaveLocationProviding = PlatformSaveLocationService.forScans(),
        imageService: ImageServiceProtocol = ImageService(),
        exportService: ExportServiceProtocol = ExportService(),
        compressPDFFile: @escaping PDFCompressor = { url, mode, progress in
            let (data, _) = try await BACEEngine().compressPDF(at: url, mode: mode, progress: progress)
            return data
        },
        sharedInbox: SharedInbox? = SharedInbox.appGroup()
    ) {
        self.state = State()
        self.saveLocationProvider = saveLocationProvider
        self.documentSaveLocationProvider = documentSaveLocationProvider
        self.imageService = imageService
        self.exportService = exportService
        self.compressPDFFile = compressPDFFile
        self.sharedInbox = sharedInbox
    }

    func action(_ action: Action) async {
        switch action {
        case .chooseFiles:
            requestFileImport(.files)
        case .chooseCompressPDF:
            requestFileImport(.compressPDF)
        case .addFiles(let urls):
            await addFiles(urls)
        case .importSharedInbox:
            await importSharedInbox()
        case .perform(let documentAction, let ids):
            await perform(documentAction, ids: ids)
        case .exportPages(let id, let pages, let format):
            guard state.isIdle, let pdf = state.pdfs.first(where: { $0.id == id }) else { return }
            let request = PageExportRequest(
                sources: [PageExportSource(url: pdf.url, rotation: pdf.rotation, pages: pages)],
                format: format
            )
            if state.pagesPDFID != nil {
                state.pendingPageExport = request
                state.pagesPDFID = nil
            } else {
                await exportPages(request)
            }
        case .didDismissPages:
            guard let request = state.pendingPageExport else { return }
            state.pendingPageExport = nil
            await exportPages(request)
        case .addExportToWorkspace:
            guard let output = state.exportToAdd else { return }
            await addFiles([output])
        case .addScan(let url):
            await addFiles([url])
            state.exportAlert = ExportAlert(
                message: DesignSystem.Scan.saved(fileName: url.lastPathComponent),
                isSuccess: true,
                output: url
            )
        case .requestRemoveAll:
            guard state.canRemoveAll else { return }
            state.isConfirmingRemoveAll = true
        case .confirmRemoveAll:
            state.isConfirmingRemoveAll = false
            recording(.removeAll) { $0.items.removeAll() }
        case .didImportFiles(let urls):
            await completeFileImport(urls)
        case .didFailFileImport(let message):
            endAwaitingImportedFiles()
            state.fileImport = nil
            state.isFileImporterPresented = false
            state.exportAlert = ExportAlert(message: message, isSuccess: false)
        case .showAlert(let message, let success):
            state.exportAlert = ExportAlert(
                message: message,
                isSuccess: success
            )
        case .recognizeText(let id):
            await recognizeText(id: id)
        case .confirmCompression(let mode):
            await confirmCompression(mode)
        }
    }

    func action(_ action: SyncAction) {
        switch action {
        case .setPDFs(let pdfs):
            state.items = pdfs.map(WorkspaceItem.pdf) + state.items.filter { $0.kind == .image }
            didChangeItems()
        case .didDismissAlert:
            state.exportAlert = nil
        case .cancelExport:
            exportTask?.cancel()
            importTask?.cancel()
            if state.isAwaitingImportedFiles {
                importerClosedAt = nil
                // Files that arrive later are ignored: `completeFileImport` needs `fileImport`.
                endAwaitingImportedFiles()
                state.fileImport = nil
            }
        case .didCancelRemoveAll:
            state.isConfirmingRemoveAll = false
        case .didChangeFileImporterPresented(let isPresented):
            state.isFileImporterPresented = isPresented
            if !isPresented, state.fileImport == .files, state.activity == nil {
                state.activity = .importing
                state.isAwaitingImportedFiles = true
                importerClosedAt = .now
                Self.importLog.notice("File importer closed; waiting for its files")
            }
        case .didCancelFileImport:
            importerClosedAt = nil
            endAwaitingImportedFiles()
            state.fileImport = nil
            state.isFileImporterPresented = false
        case .select(let id, let modifier):
            select(id, modifier)
        case .selectAll:
            state.selection.selectAll(state.items.map(\.id))
        case .deselectAll:
            state.selection.clear()
        case .moveFocus(let offset, let extending):
            state.selection.step(by: offset, in: state.items.map(\.id), extending: extending)
        case .move(let id, let index):
            recording(.move) { $0.items.move(id: id, to: index) }
        case .remove(let ids):
            recording(.remove) { $0.items.removeAll { ids.contains($0.id) } }
        case .rotate(let id, let direction):
            recording(.rotate) { state in
                guard let index = state.items.firstIndex(where: { $0.id == id }) else { return }
                state.items[index].rotate(direction)
            }
        case .rotateSelection(let direction):
            let selected = state.selection.ids
            guard !selected.isEmpty else { return }
            recording(.rotate) { state in
                for index in state.items.indices where selected.contains(state.items[index].id) {
                    state.items[index].rotate(direction)
                }
            }
        case .rotateAll(let direction):
            recording(.rotateAll) { state in
                for index in state.items.indices {
                    state.items[index].rotate(direction)
                }
            }
        case .rotatePages(let id, let pages, let direction):
            updatePDF(id, edit: .rotatePages) { $0.rotatePages(pages, direction) }
        case .rotateAllPages(let id, let direction):
            updatePDF(id, edit: .rotateAllPages) { $0.rotationAngle = $0.rotationAngle.rotated(direction) }
        case .showPages(let id):
            guard state.activity == nil, state.pdfs.contains(where: { $0.id == id }) else { return }
            state.pagesPDFID = id
        case .didChangePagesPresented(let isPresented):
            if !isPresented { state.pagesPDFID = nil }
        case .toggleQuickLook:
            state.quickLookURL = state.quickLookURL == nil ? quickLookCandidate()?.url : nil
        case .didChangeQuickLook(let url):
            state.quickLookURL = url
        case .open(let id):
            guard let item = state.items.first(where: { $0.id == id }) else { return }
            switch item {
            case .pdf: self.action(SyncAction.showPages(id: id))
            case .image: state.quickLookURL = item.url
            }
        case .undo:
            stepHistory { history, current in history.undo(current: current) }
        case .redo:
            stepHistory { history, current in history.redo(current: current) }
        case .dismissRecognizedText:
            state.recognizedText = nil
        case .cancelCompression:
            state.compressionPrompt = nil
            state.acceptedCompression = nil
            releaseUnusedFileAccess()
        case .acceptCompression(let mode):
            guard var prompt = state.compressionPrompt else { return }
            prompt.selected = mode
            CompressionPreference.mode = mode
            state.acceptedCompression = prompt
            state.compressionPrompt = nil
        }
    }

    // MARK: - Text recognition

    private func recognizeText(id: UUID) async {
        guard let item = state.items.first(where: { $0.id == id }) else { return }
        state.recognizedText = .loading(pageTitle: item.name)
        let url = item.url
        let image: CGImage?
        switch item.kind {
        case .image:
            image = await Task.detached { [imageService] in
                imageService.thumbnail(for: url, maxPixelSize: 2000)
            }.value
        case .pdf:
            image = await PDFPageThumbnailer(url: url).thumbnail(at: 0, maxPixelSize: 2000)
        }
        guard let image else {
            state.recognizedText = .empty
            return
        }
        let text = (try? await TextRecognizer.recognize(in: image)) ?? RecognizedText(runs: [])
        state.recognizedText = text.isEmpty ? .empty : .ready(text.string)
    }

    // MARK: - Selection

    private func select(_ id: UUID, _ modifier: SelectionModifier) {
        guard state.items.contains(id: id) else { return }
        switch modifier {
        case .none: state.selection.click(id)
        case .command: state.selection.commandClick(id)
        case .shift: state.selection.shiftClick(id, in: state.items.map(\.id))
        }
    }

    /// The focused file when it's selected, else the first selected one, else the first file.
    private func quickLookCandidate() -> WorkspaceItem? {
        if let focus = state.selection.focus, state.selection.contains(focus),
            let item = state.items.first(where: { $0.id == focus })
        {
            return item
        }
        return state.selectedItems.first ?? state.items.first
    }

    // MARK: - Editing and undo

    /// Applies `change` and, if it changed the list, records the previous list for undo.
    private func recording(_ edit: Edit, _ change: (inout State) -> Void) {
        guard state.activity == nil else { return }
        let before = state.items
        change(&state)
        guard state.items != before else { return }
        state.history.record(before, label: edit)
        didChangeItems()
    }

    private func updatePDF(_ id: UUID, edit: Edit, _ change: @escaping (inout PDFItem) -> Void) {
        recording(edit) { state in
            guard let index = state.items.firstIndex(where: { $0.id == id }),
                case .pdf(var pdf) = state.items[index]
            else { return }
            change(&pdf)
            state.items[index] = .pdf(pdf)
        }
    }

    private func stepHistory(
        _ step: (inout UndoHistory<[WorkspaceItem], Edit>, [WorkspaceItem]) -> [WorkspaceItem]?
    ) {
        guard state.activity == nil,
            let target = step(&state.history, state.items)
        else { return }
        state.items = target
        didChangeItems()
    }

    /// Keeps the selection, the page view and file access in line with the list.
    private func didChangeItems() {
        state.selection.prune(keeping: state.items.map(\.id))
        if let id = state.pagesPDFID, !state.pdfs.contains(where: { $0.id == id }) {
            state.pagesPDFID = nil
        }
        if let url = state.quickLookURL, !state.items.contains(where: { $0.url == url }) {
            state.quickLookURL = nil
        }
        releaseUnusedFileAccess()
    }

    /// Ends security-scoped access for files that are neither listed nor reachable through undo.
    private func releaseUnusedFileAccess() {
        let reachable = ([state.items] + state.history.snapshots).flatMap { $0.map(\.url) }
        securityScopedAccess.retainOnly(Set(reachable))
    }

    // MARK: - Adding files

    private func requestFileImport(_ request: FileImportRequest) {
        guard state.canEdit else { return }
        state.fileImport = request
        state.isFileImporterPresented = true
    }

    private func completeFileImport(_ urls: [URL]) async {
        // Hands the busy state over to `addFiles`, which takes it again before it awaits
        // anything, so the progress card stays up without a gap.
        endAwaitingImportedFiles()
        if let closedAt = importerClosedAt {
            importerClosedAt = nil
            Self.importLog.notice(
                "File importer handed over \(urls.count, privacy: .public) files \(Self.milliseconds(since: closedAt), privacy: .public) ms after closing"
            )
        }
        guard let request = state.fileImport else { return }
        state.fileImport = nil
        state.isFileImporterPresented = false

        switch request {
        case .files:
            securityScopedAccess.begin(urls)
            await addFiles(urls)
            releaseUnusedFileAccess()
        case .compressPDF:
            guard let url = urls.first else { return }
            securityScopedAccess.begin([url])
            state.compressionPrompt = CompressionPrompt(
                ids: nil,
                selected: CompressionPreference.mode,
                sourcePDF: url
            )
        case .splitDestination(let sources):
            guard let directory = urls.first else { return }
            await split(sources, into: directory)
        }
    }

    private func importSharedInbox() async {
        guard let sharedInbox else { return }
        do {
            let taken = try SharedInboxImporter.takePending(from: sharedInbox)
            guard !taken.copies.isEmpty else { return }
            await addFiles(taken.copies)
            sharedInbox.remove(taken.originals)
        } catch {
            state.exportAlert = ExportAlert(
                message: DesignSystem.Share.importFailed,
                isSuccess: false
            )
        }
    }

    private func addFiles(_ urls: [URL]) async {
        guard state.activity == nil else { return }
        var seen = Set(state.items.map(\.url))
        let candidates = urls.filter { seen.insert($0).inserted }
        guard !candidates.isEmpty else { return }

        let imageURLs = DroppedFileKind.image.filter(candidates)
        state.activity = .importing
        let imageService = imageService
        let pdfURLs = DroppedFileKind.pdf.filter(candidates)
        let readStart = ContinuousClock.now
        let task = Task { await Self.readFiles(images: imageURLs, pdfs: pdfURLs, using: imageService) }
        importTask = task
        let loaded = await task.value
        importTask = nil
        state.activity = nil
        Self.importLog.notice(
            "Read \(candidates.count, privacy: .public) files in \(Self.milliseconds(since: readStart), privacy: .public) ms, cancelled: \(task.isCancelled, privacy: .public)"
        )

        // Cancel adds nothing and says nothing; copies made only for this import go too.
        if task.isCancelled {
            let reachable = Set(([state.items] + state.history.snapshots).flatMap { $0.map(\.url) })
            ImportedFileStorage.discard(candidates.filter { !reachable.contains($0) })
            return
        }

        // The list may have changed while images were loading.
        var current = Set(state.items.map(\.url))
        var unreadableURLs: [URL] = []
        var newItems: [WorkspaceItem] = []
        for url in candidates {
            let item: WorkspaceItem
            if DroppedFileKind.pdf.accepts(url) {
                item = .pdf(PDFItem(url: url))
            } else if let image = loaded[url], let thumbnail = image.thumbnail {
                item = .image(ImageItem(url: url, thumbnail: thumbnail, pixelSize: image.pixelSize))
            } else {
                unreadableURLs.append(url)
                continue
            }
            if current.insert(url).inserted {
                newItems.append(item)
            }
        }

        if !unreadableURLs.isEmpty {
            state.exportAlert = ExportAlert(
                message: DesignSystem.Alerts.skippedFiles(unreadableURLs),
                isSuccess: false
            )
        }

        guard !newItems.isEmpty else { return }
        recording(.add) { $0.items.append(contentsOf: newItems) }
    }

    private struct LoadedImage: Sendable {
        let thumbnail: CGImage?
        let pixelSize: CGSize?
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        return Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
    }

    /// Ends the busy state shown while the file importer was handing over its files.
    private func endAwaitingImportedFiles() {
        guard state.isAwaitingImportedFiles else { return }
        state.isAwaitingImportedFiles = false
        if state.activity == .importing {
            state.activity = nil
        }
    }

    /// Reads every new file off the main actor, stopping between files when cancelled:
    /// thumbnails for images, and each PDF's first page and page count into the grid's
    /// preview cache. Reading is what makes the system fetch a file that isn't on the device
    /// yet, so the progress card covers that wait and the cards appear ready.
    @concurrent
    private nonisolated static func readFiles(
        images: [URL],
        pdfs: [URL],
        using imageService: any ImageServiceProtocol
    ) async -> [URL: LoadedImage] {
        let loaded = await loadImages(images, using: imageService)
        for url in pdfs {
            if Task.isCancelled { break }
            _ = await Previews.cache.preview(for: url, maxPixelSize: DesignSystem.Layout.previewPixelSize)
        }
        return loaded
    }

    /// Stops between images when the task is cancelled.
    @concurrent
    private nonisolated static func loadImages(
        _ urls: [URL],
        using imageService: any ImageServiceProtocol
    ) async -> [URL: LoadedImage] {
        var loaded: [URL: LoadedImage] = [:]
        for url in urls where loaded[url] == nil {
            if Task.isCancelled { break }
            loaded[url] = LoadedImage(
                thumbnail: imageService.thumbnail(for: url, maxPixelSize: thumbnailMaxPixelSize),
                pixelSize: imageService.pixelSize(for: url)
            )
        }
        return loaded
    }

    /// Twice the largest card (320 pt) plus some room, so previews stay sharp on Retina.
    private nonisolated static let thumbnailMaxPixelSize = 800

    // MARK: - Export

    /// Runs `work` off the main actor with `activity` shown, then presents its result.
    /// After Cancel, a failure or `.cancelled` shows nothing, but a success means the output
    /// was already written before Cancel took effect, so it is kept and reported as saved.
    private func runExport(
        _ activity: Activity,
        _ work: @escaping @Sendable () async -> ExportAlert
    ) async {
        state.activity = activity
        state.activityProgress = nil
        state.exportAlert = nil
        let task = Task { await work() }
        exportTask = task
        let alert = await task.value
        exportTask = nil
        state.activity = nil
        state.activityProgress = nil
        state.exportAlert = task.isCancelled && !alert.isSuccess ? nil : alert
    }

    private func perform(_ action: DocumentAction, ids: Set<UUID>?) async {
        guard state.availability(of: action, ids: ids).isAvailable else { return }
        if action == .convert {
            state.compressionPrompt = CompressionPrompt(ids: ids, selected: CompressionPreference.mode)
            return
        }
        await export(action, ids: ids)
    }

    private func confirmCompression(_ mode: CompressionMode) async {
        if state.acceptedCompression == nil {
            action(.acceptCompression(mode))
        }
        guard let prompt = state.acceptedCompression else { return }
        state.acceptedCompression = nil
        if let source = prompt.sourcePDF {
            await saveCompressedPDF(source, mode: mode)
            return
        }
        await export(.convert, ids: prompt.ids)
    }

    /// Redraws `source` with `mode` and writes the new PDF. On iOS that is Beaver's folder;
    /// on the Mac the save panel asks where. Cancel, or a save location that declines, writes
    /// nothing. The workspace list is unchanged.
    private func saveCompressedPDF(_ source: URL, mode: CompressionMode) async {
        let fileName = source.lastPathComponent
        guard
            let destination = documentSaveLocationProvider.saveLocation(
                defaultName: fileName,
                prompt: DesignSystem.Actions.compressPDF
            )
        else {
            releaseUnusedFileAccess()
            return
        }

        let compress = compressPDFFile
        await runExport(.compressing) {
            do {
                try Task.checkCancellation()
                let data = try await compress(source, mode) { [weak self] fraction in
                    Task { @MainActor in
                        self?.state.activityProgress = fraction
                    }
                }
                try Task.checkCancellation()
                try data.write(to: destination, options: .atomic)
                return ExportAlert(
                    message: DesignSystem.Scan.saved(fileName: destination.lastPathComponent),
                    isSuccess: true,
                    output: destination
                )
            } catch is CancellationError {
                return .cancelled
            } catch CompressionError.cancelled {
                return .cancelled
            } catch {
                return ExportAlert(message: DesignSystem.Actions.compressPDFFailed, isSuccess: false)
            }
        }
        releaseUnusedFileAccess()
        if state.exportAlert?.isSuccess != true {
            documentSaveLocationProvider.discardIfUnused(destination)
        }
    }

    private func export(_ action: DocumentAction, ids: Set<UUID>?) async {
        guard state.availability(of: action, ids: ids).isAvailable else { return }
        let sources = action.sources(from: state.targets(for: ids))

        if let format = action.imageFormat {
            let pdfs = sources.pdfs
            await exportPages(
                PageExportRequest(
                    sources: pdfs.map { PageExportSource(url: $0.url, rotation: $0.rotation) },
                    format: format
                ))
            return
        }

        if action == .split {
            requestFileImport(.splitDestination(sources.map(\.exportSource)))
            return
        }

        guard
            let saveURL = saveLocationProvider.saveLocation(
                defaultName: action.defaultFileName,
                prompt: action.savePrompt
            )
        else {
            return
        }

        let exportService = exportService
        switch action {
        case .merge:
            let pdfs = sources.pdfs
            await runExport(.merging) {
                await exportService.mergePDFs(urls: pdfs.map(\.url), rotations: pdfs.map(\.rotation), to: saveURL)
            }
        case .convert:
            let images = sources.images
            let recognizeText = TextSearchablePreference.isEnabled
            await runExport(.converting) {
                await exportService.convertImages(
                    urls: images.map(\.url),
                    rotations: images.map(\.rotationAngle),
                    to: saveURL,
                    recognizeText: recognizeText
                )
            }
        case .combine:
            let exportSources = sources.map(\.exportSource)
            await runExport(.combining) {
                await exportService.combine(sources: exportSources, to: saveURL)
            }
        case .split, .exportPNG, .exportJPEG:
            break
        }
        discardLocationIfUnused(saveURL)
    }

    /// After an export that saved nothing, lets the save location remove a folder it made for it.
    private func discardLocationIfUnused(_ location: URL) {
        guard state.exportAlert?.isSuccess != true else { return }
        saveLocationProvider.discardIfUnused(location)
    }

    // MARK: - Page export

    /// Saves one file (a PDF of the pages, or a single page image) where the person chooses, or
    /// several page images into a folder. Unreadable and password-protected PDFs are reported
    /// before anything is asked.
    private func exportPages(_ request: PageExportRequest) async {
        guard state.isIdle, !request.sources.isEmpty else { return }

        let counts = await Self.pageCounts(request.sources)
        guard state.isIdle else { return }

        var readable: [(source: PageExportSource, count: Int)] = []
        var skippedURLs: [URL] = []
        var firstError: PageExportError?
        for (source, count) in zip(request.sources, counts) {
            switch count {
            case .success(let count):
                readable.append((source, count))
            case .failure(let error):
                skippedURLs.append(source.url)
                firstError = firstError ?? error
            }
        }

        guard let first = readable.first else {
            let message =
                firstError.map(DesignSystem.Alerts.pageExportFailed) ?? DesignSystem.Alerts.failedToSaveAnyImages
            state.exportAlert = ExportAlert(
                message: DesignSystem.Alerts.message(message, skipped: request.sources.count > 1 ? skippedURLs : []),
                isSuccess: false
            )
            return
        }

        let format = request.format
        let exportService = exportService
        let skipped = skippedURLs
        let total = readable.reduce(0) { $0 + $1.count }

        if format == .pdf || total == 1 {
            let source = first.source
            let pages = source.pages ?? Array(0..<first.count)
            let fileName =
                format == .pdf
                ? PDFPageExporter.pdfFileName(sourceURL: source.url, pages: pages)
                : PDFPageExporter.imageFileName(sourceURL: source.url, pageIndex: pages.first ?? 0, format: format)
            guard
                let destination = saveLocationProvider.saveLocation(
                    defaultName: fileName,
                    prompt: format == .pdf
                        ? DesignSystem.FileNames.savePagesPrompt : DesignSystem.FileNames.saveImagePrompt,
                    contentType: format.contentType
                )
            else { return }

            await runExport(format == .pdf ? .exportingPages : .exportingImages) {
                await exportService.exportPages(source, as: format, to: destination).noting(skipped: skipped)
            }
            discardLocationIfUnused(destination)
            return
        }

        guard
            let directory = saveLocationProvider.folderLocation(
                defaultName: PDFPageExporter.imageFolderName(sourceURL: first.source.url),
                prompt: DesignSystem.FileNames.saveImagesPrompt
            )
        else { return }

        let isScoped = directory.startAccessingSecurityScopedResource()
        defer {
            if isScoped { directory.stopAccessingSecurityScopedResource() }
        }

        let sources = readable.map(\.source)
        await runExport(.exportingImages) {
            await exportService.exportPageImages(sources, as: format, into: directory).noting(skipped: skipped)
        }
        discardLocationIfUnused(directory)
    }

    @concurrent
    private nonisolated static func pageCounts(_ sources: [PageExportSource]) async -> [Result<Int, PageExportError>] {
        let exporter = PDFPageExporter()
        return sources.map { source in
            Result { () throws(PageExportError) in try exporter.pageCount(of: source) }
        }
    }

    private func split(_ sources: [ExportSource], into directory: URL) async {
        guard !sources.isEmpty, state.activity == nil else { return }

        let isScoped = directory.startAccessingSecurityScopedResource()
        defer {
            if isScoped { directory.stopAccessingSecurityScopedResource() }
        }

        let exportService = exportService
        let pdfs: [(URL, PDFRotation)] = sources.compactMap { source in
            if case .pdf(let url, let rotation) = source { return (url, rotation) }
            return nil
        }

        await runExport(.splitting) {
            if pdfs.count == sources.count {
                return await exportService.splitPDFs(urls: pdfs.map(\.0), rotations: pdfs.map(\.1), into: directory)
            }
            return await exportService.split(sources: sources, into: directory)
        }
    }
}

extension ExportAlert {
    /// Adds the files that were left out before the export began to the message.
    fileprivate func noting(skipped urls: [URL]) -> ExportAlert {
        guard !urls.isEmpty, self != .cancelled else { return self }
        return ExportAlert(
            message: DesignSystem.Alerts.message(message, skipped: urls),
            isSuccess: isSuccess,
            output: output,
            sharedFiles: sharedFiles
        )
    }
}
