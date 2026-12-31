#if os(iOS)
import AsyncReactor
import BeaverCore
import PhotosUI
import QuickLook
import SwiftUI

/// Beaver on iPhone and iPad: one grid of PDFs and images in output order, inside a
/// navigation stack. Add and the actions sit in the bottom toolbar within thumb reach;
/// Select switches the grid to choosing files, as in Photos and Files.
struct MobileMainView: View {
    @EnvironmentObject private var reactor: BeaverReactor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isSelecting = false
    @State private var isDropTargeted = false
    @State private var isPhotoPickerPresented = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var photoImport: Task<Void, Never>?
    @State private var scanRequest: ScanRequest?
    @State private var documentPendingEdit: ExportedDocument?
    @State private var isScanPhotoPickerPresented = false
    @State private var scanPhotoSelection: [PhotosPickerItem] = []
    @State private var isCameraDeniedPresented = false
    @State private var exportedDocuments: [ExportedDocument] = []
    @State private var isLibrarySelecting = false
    @State private var selectedLibraryIDs: Set<URL> = []
    @State private var libraryShare: LibrarySharePayload?
    @State private var documentsPendingBulkDeletion: [ExportedDocument] = []

    private let exportedDocumentStore = ExportedDocumentStore()

    @ActionBinding(
        BeaverReactor.self,
        keyPath: \.isFileImporterPresented,
        action: BeaverReactor.SyncAction.didChangeFileImporterPresented
    )
    private var isFileImporterPresented: Bool

    @ActionBinding(
        BeaverReactor.self,
        keyPath: \.isPagesPresented,
        action: BeaverReactor.SyncAction.didChangePagesPresented
    )
    private var isPagesPresented: Bool

    @ActionBinding(
        BeaverReactor.self,
        keyPath: \.quickLookURL,
        action: BeaverReactor.SyncAction.didChangeQuickLook
    )
    private var quickLookURL: URL?

    private var state: BeaverReactor.State { reactor.state }

    private var recognizedTextBinding: Binding<RecognizedTextSheet.Content?> {
        Binding(
            get: { reactor.state.recognizedText },
            set: { value in
                if value == nil {
                    reactor.action(.dismissRecognizedText)
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            droppableContent
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(isSelecting ? .inline : .automatic)
                .toolbar {
                    if isLibraryVisible {
                        MobileLibraryToolbar(
                            isSelecting: $isLibrarySelecting,
                            selectedCount: selectedLibraryIDs.count,
                            onShare: shareSelectedLibraryDocuments,
                            onDelete: {
                                documentsPendingBulkDeletion = selectedLibraryDocuments
                            }
                        )
                        if !isLibrarySelecting {
                            workspaceToolbar
                        }
                    } else {
                        workspaceToolbar
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { statusBar }
                .animation(reduceMotion ? nil : .snappy, value: state.isEmpty)
                .animation(reduceMotion ? nil : .snappy, value: state.activity)
                .animation(reduceMotion ? nil : .snappy, value: state.exportAlert)
                .animation(reduceMotion ? nil : .snappy, value: photoImport != nil)
        }
        .overlay { progressOverlay }
        .photosPicker(
            isPresented: $isPhotoPickerPresented,
            selection: $photoSelection,
            maxSelectionCount: nil,
            selectionBehavior: .ordered,
            matching: .images,
            preferredItemEncoding: .current
        )
        .onChange(of: photoSelection) { _, items in
            importPhotos(items)
        }
        .onChange(of: scanPhotoSelection) { _, items in
            guard !items.isEmpty else { return }
            scanPhotoSelection = []
            scanRequest = ScanRequest(source: .photos(items))
        }
        .fullScreenCover(item: $scanRequest) { request in
            ScanFlowView(request: request) { url in
                scanRequest = nil
                reactor.send(.addScan(url))
            }
        }
        .fullScreenCover(item: $documentPendingEdit) { document in
            ScanFlowView(request: ScanRequest(source: .existingPDF(document.url))) { _ in
                documentPendingEdit = nil
                reloadExportedDocuments()
            }
        }
        .alert(DesignSystem.Scan.cameraDeniedTitle, isPresented: $isCameraDeniedPresented) {
            Button(DesignSystem.Scan.openSettings) { ScanSettings.open() }
            Button(DesignSystem.Scan.cancel, role: .cancel) {}
        } message: {
            Text(DesignSystem.Scan.cameraDeniedMessage)
        }
        .quickLookPreview($quickLookURL, in: quickLookURLs)
        .sheet(item: $libraryShare) { payload in
            ActivityShareSheet(urls: payload.urls)
        }
        .alert(
            bulkDeleteTitle,
            isPresented: isBulkDeletePresented
        ) {
            Button(DesignSystem.Mobile.deleteExport, role: .destructive) {
                let documents = documentsPendingBulkDeletion
                documentsPendingBulkDeletion = []
                deleteSelectedLibraryDocuments(documents)
            }
            Button(DesignSystem.Mobile.cancel, role: .cancel) {
                documentsPendingBulkDeletion = []
            }
        } message: {
            Text(bulkDeleteMessage)
        }
        .sheet(isPresented: $isPagesPresented, onDismiss: { reactor.send(.didDismissPages) }) {
            if let pdf = state.pagesPDF {
                PDFPagesView(pdf: pdf)
                    .environmentObject(reactor)
            }
        }
        .removeAllConfirmation(reactor: reactor)
        .compressionSavePrompt(reactor: reactor)
        .exportAlert(reactor: reactor)
        .sheet(item: recognizedTextBinding) { _ in
            RecognizedTextSheet(content: recognizedTextBinding)
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: FileImportRequest.allowedContentTypes(for: state.fileImport),
            allowsMultipleSelection: state.fileImport?.allowsMultipleSelection ?? false,
            onCompletion: { result in
                switch result {
                case .success(let urls):
                    reactor.send(.didImportFiles(urls))
                case .failure(let error):
                    reactor.send(.didFailFileImport(error.localizedDescription))
                }
            },
            onCancellation: { reactor.action(.didCancelFileImport) }
        )
        .modifier(FileDialogConfirmationLabel(label: state.fileImport?.confirmationLabel))
        .focusedSceneObject(reactor)
        .task {
            UITestLaunch.prepareWorkspace(reactor: reactor)
            let urls = UITestLaunch.scanReviewImageURLs()
            if !urls.isEmpty {
                scanRequest = ScanRequest(source: .fixture(urls))
            }
            reloadExportedDocuments()
            importSharedInboxIfNeeded()
            if IntegrationLaunch.consumeOpenScan() {
                startScan()
            }
        }
        .onOpenURL { url in
            importSharedInboxIfNeeded()
            if url.host == "scan" {
                startScan()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                reloadExportedDocuments()
                importSharedInboxIfNeeded()
                if IntegrationLaunch.consumeOpenScan() {
                    startScan()
                }
            }
        }
        .onChange(of: state.isEmpty) { _, isEmpty in
            if isEmpty {
                isSelecting = false
                reloadExportedDocuments()
            } else {
                isLibrarySelecting = false
                selectedLibraryIDs = []
            }
        }
        .onChange(of: state.exportAlert) { _, alert in
            if alert?.isSuccess == true {
                reloadExportedDocuments()
            }
        }
        .onChange(of: isSelecting) { _, selecting in
            if !selecting { reactor.action(.deselectAll) }
        }
        .onChange(of: isLibrarySelecting) { _, selecting in
            if !selecting { selectedLibraryIDs = [] }
        }
        .sensoryFeedback(trigger: state.exportAlert) { _, alert in
            guard let alert else { return nil }
            return alert.isSuccess ? .success : .error
        }
    }

    private var title: String {
        if isSelecting {
            let count = state.selection.count
            return count == 0 ? DesignSystem.Mobile.selectItems : DesignSystem.Mobile.selectedTitle(count)
        }
        if isLibraryVisible {
            return DesignSystem.Mobile.libraryTitle
        }
        return DesignSystem.Workspace.title
    }

    private var isLibraryVisible: Bool {
        state.isEmpty && !exportedDocuments.isEmpty
    }

    private var selectedLibraryDocuments: [ExportedDocument] {
        exportedDocuments.filter { selectedLibraryIDs.contains($0.id) }
    }

    private var isBulkDeletePresented: Binding<Bool> {
        Binding(
            get: { !documentsPendingBulkDeletion.isEmpty },
            set: { if !$0 { documentsPendingBulkDeletion = [] } }
        )
    }

    private var bulkDeleteTitle: String {
        documentsPendingBulkDeletion.count == 1
            ? DesignSystem.Mobile.deleteExportTitle
            : DesignSystem.Mobile.deleteExportsTitle
    }

    private var bulkDeleteMessage: String {
        if documentsPendingBulkDeletion.count == 1, let name = documentsPendingBulkDeletion.first?.name {
            return DesignSystem.Mobile.deleteExportMessage(name)
        }
        return DesignSystem.Mobile.deleteExportsMessage(documentsPendingBulkDeletion.count)
    }

    @ToolbarContentBuilder
    private var workspaceToolbar: some ToolbarContent {
        MobileWorkspaceToolbar(
            reactor: reactor,
            isSelecting: $isSelecting,
            onAddPhotos: { isPhotoPickerPresented = true },
            onAddFiles: { reactor.send(.chooseFiles) },
            onCompressPDF: { reactor.send(.chooseCompressPDF) },
            onScan: startScan,
            onScanFromPhoto: { isScanPhotoPickerPresented = true }
        )
    }

    /// iPad takes PDFs and images dragged in from Files or another app.
    private var droppableContent: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .fileDrop(isTargeted: $isDropTargeted) { urls in
                reactor.send(.addFiles(urls))
            }
            // Its own picker, so photos picked to scan never land in the list as they are.
            .photosPicker(
                isPresented: $isScanPhotoPickerPresented,
                selection: $scanPhotoSelection,
                maxSelectionCount: nil,
                selectionBehavior: .ordered,
                matching: .images,
                preferredItemEncoding: .current
            )
            .overlay {
                if isDropTargeted && (!state.isEmpty || !exportedDocuments.isEmpty) {
                    DropHighlight()
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if state.isEmpty {
            if exportedDocuments.isEmpty {
                MobileEmptyStateView(isTargeted: isDropTargeted)
            } else {
                MobileLibraryView(
                    documents: exportedDocuments,
                    isSelecting: isLibrarySelecting,
                    selectedIDs: $selectedLibraryIDs,
                    onSelect: { document in
                        quickLookURL = document.url
                    },
                    onRename: renameExportedDocument,
                    onEdit: { document in
                        documentPendingEdit = document
                    },
                    onDelete: deleteExportedDocument,
                    onDocumentAction: handleLibraryAction
                )
            }
        } else {
            MobileWorkspaceGrid(isSelecting: isSelecting)
        }
    }

    private var quickLookURLs: [URL] {
        state.isEmpty ? exportedDocuments.map(\.url) : state.items.map(\.url)
    }

    private func reloadExportedDocuments() {
        exportedDocuments = exportedDocumentStore.loadDocuments()
        let validIDs = Set(exportedDocuments.map(\.id))
        selectedLibraryIDs = selectedLibraryIDs.intersection(validIDs)
        if exportedDocuments.isEmpty {
            isLibrarySelecting = false
        }
    }

    private func renameExportedDocument(_ document: ExportedDocument, to newName: String) {
        do {
            let renamed = try exportedDocumentStore.rename(document, to: newName)
            if let index = exportedDocuments.firstIndex(where: { $0.id == document.id }) {
                exportedDocuments[index] = renamed
            }
            if quickLookURL == document.url {
                quickLookURL = renamed.url
            }
        } catch {
            reactor.send(.showAlert(message: error.localizedDescription, success: false))
        }
    }

    private func deleteExportedDocument(_ document: ExportedDocument) {
        do {
            try exportedDocumentStore.delete(document)
            exportedDocuments.removeAll { $0.id == document.id }
            selectedLibraryIDs.remove(document.id)
            if quickLookURL == document.url {
                quickLookURL = nil
            }
            if exportedDocuments.isEmpty {
                isLibrarySelecting = false
            }
        } catch {
            reactor.send(.showAlert(message: error.localizedDescription, success: false))
        }
    }

    private func shareSelectedLibraryDocuments() {
        let urls = selectedLibraryDocuments.map(\.url)
        guard !urls.isEmpty else { return }
        libraryShare = LibrarySharePayload(urls: urls)
    }

    private func deleteSelectedLibraryDocuments(_ documents: [ExportedDocument]) {
        for document in documents {
            deleteExportedDocument(document)
        }
        isLibrarySelecting = false
        selectedLibraryIDs = []
    }

    /// Adds the saved file to the workspace. Merge and Combine stop there so more files can
    /// join; Split, Convert and the image exports run on that file next.
    private func handleLibraryAction(_ document: ExportedDocument, _ action: DocumentAction) {
        Task {
            await reactor.action(.addFiles([document.url]))
            switch action {
            case .merge, .combine:
                return
            case .split, .convert, .exportPNG, .exportJPEG:
                await reactor.action(.perform(action))
            }
        }
    }

    /// Centered progress over the whole screen while photos load or an export runs. Both
    /// stop on Cancel: photo loading between photos, exports before anything is kept.
    @ViewBuilder
    private var progressOverlay: some View {
        if photoImport != nil {
            ProgressOverlay(title: DesignSystem.Mobile.addingPhotos) {
                photoImport?.cancel()
                photoImport = nil
            }
        } else if let activity = state.activity {
            ProgressOverlay(title: activity.title, fractionCompleted: state.activityProgress) {
                reactor.action(.cancelExport)
            }
        }
    }

    /// What to do with the new PDF.
    @ViewBuilder
    private var statusBar: some View {
        if state.activity == nil, photoImport == nil, let alert = state.exportAlert, alert.isSuccess {
            ExportBanner(
                alert: alert,
                onAddToWorkspace: state.exportToAdd.map { _ in
                    { reactor.send(.addExportToWorkspace) }
                }
            ) {
                reactor.action(.didDismissAlert)
            }
            // A new export gets a new banner, with its own timer.
            .id(alert.message)
            .transition(barTransition)
        }
    }

    private func importSharedInboxIfNeeded() {
        guard !UITestLaunch.isEnabled else { return }
        reactor.send(.importSharedInbox)
    }

    /// Opens the document camera, or explains how to turn the camera back on.
    private func startScan() {
        if ScanAvailability.isCameraDenied {
            isCameraDeniedPresented = true
        } else {
            scanRequest = ScanRequest(source: .camera)
        }
    }

    /// Copies the picked photos in, in the order they were picked, and adds them.
    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photoSelection = []
        photoImport?.cancel()
        photoImport = Task {
            let result = await PhotoLibraryImporter.load(items)
            guard !Task.isCancelled else {
                // Photos copied in before Cancel never reach the list.
                PhotoLibraryImporter.discard(result.urls)
                return
            }
            photoImport = nil
            if !result.urls.isEmpty {
                reactor.send(.addFiles(result.urls))
            }
            if result.failedCount > 0 {
                reactor.send(
                    .showAlert(message: DesignSystem.Mobile.photosFailed(result.failedCount), success: false))
            }
        }
    }

    private var barTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }
}
#endif
