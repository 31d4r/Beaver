import Testing

@testable import Beaver

/// The iOS toolbar keeps Add on an empty workspace and hides Select and Actions.
@MainActor
struct MobileToolbarLayoutTests {
    private func makeReactor() -> BeaverReactor {
        BeaverReactor(
            saveLocationProvider: MockSaveLocationProvider(),
            imageService: MockImageService()
        )
    }

    @Test func anEmptyWorkspaceShowsTheAddMenu() {
        let layout = MobileToolbarLayout(makeReactor().state)
        #expect(
            layout
                == MobileToolbarLayout(
                    showsMoreMenu: false,
                    showsSelect: false,
                    showsAddMenu: true,
                    showsActionsMenu: false
                ))
        #expect(layout.showsBottomBar)
    }

    @Test func filesBringBackAddSelectMoreAndActions() async {
        let reactor = makeReactor()
        await reactor.action(.addFiles([TestFixtures.samplePDF]))
        let layout = MobileToolbarLayout(reactor.state)
        #expect(
            layout
                == MobileToolbarLayout(
                    showsMoreMenu: true,
                    showsSelect: true,
                    showsAddMenu: true,
                    showsActionsMenu: true
                ))
        #expect(layout.showsBottomBar)
    }

    /// Emptied by Remove All, the more menu stays for Undo, and Add stays so files can come back.
    @Test func moreStaysForUndoAfterRemovingEverything() async {
        let reactor = makeReactor()
        await reactor.action(.addFiles([TestFixtures.samplePDF]))
        await reactor.action(.requestRemoveAll)
        await reactor.action(.confirmRemoveAll)
        #expect(reactor.state.isEmpty && reactor.state.canUndo)

        let layout = MobileToolbarLayout(reactor.state)
        #expect(layout.showsMoreMenu)
        #expect(layout.showsAddMenu && layout.showsBottomBar)
        #expect(!layout.showsSelect && !layout.showsActionsMenu)

        reactor.action(.undo)
        #expect(MobileToolbarLayout(reactor.state).showsAddMenu)
    }

    /// Undoing the first add empties the workspace; Redo can bring the file back.
    @Test func redoAloneKeepsTheMoreMenu() {
        var state = BeaverReactor.State()
        state.history.record([], label: .removeAll)
        _ = state.history.undo(current: [])
        #expect(state.isEmpty && !state.canUndo && state.canRedo)
        #expect(MobileToolbarLayout(state).showsMoreMenu)
        #expect(MobileToolbarLayout(state).showsAddMenu)
        #expect(MobileToolbarLayout(state).showsBottomBar)
        #expect(!MobileToolbarLayout(state).showsSelect && !MobileToolbarLayout(state).showsActionsMenu)
    }

    @Test func libraryBrowseShowsSelectAndAdd() {
        let layout = MobileLibraryToolbarLayout(isSelecting: false)
        #expect(layout.showsSelect)
        #expect(layout.showsAdd)
        #expect(!layout.showsDismiss)
        #expect(!layout.showsShareAndDelete)
    }

    @Test func librarySelectingShowsDismissShareAndDeleteWithoutAdd() {
        let layout = MobileLibraryToolbarLayout(isSelecting: true)
        #expect(layout.showsDismiss)
        #expect(layout.showsShareAndDelete)
        #expect(!layout.showsSelect)
        #expect(!layout.showsAdd)
    }
}
