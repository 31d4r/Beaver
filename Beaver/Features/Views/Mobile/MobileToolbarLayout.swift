/// Which browsing controls the iOS toolbar shows. Kept out of the view, and built on macOS too,
/// so the tests cover it.
///
/// An empty workspace points at the Add menu in the bottom bar. Select and Actions stay
/// hidden until there are documents. The more menu appears when Undo or Redo would do
/// something, such as right after Remove All.
struct MobileToolbarLayout: Equatable {
    var showsMoreMenu: Bool
    var showsSelect: Bool
    var showsAddMenu: Bool
    var showsActionsMenu: Bool

    var showsBottomBar: Bool { showsAddMenu || showsActionsMenu }

    init(showsMoreMenu: Bool, showsSelect: Bool, showsAddMenu: Bool, showsActionsMenu: Bool) {
        self.showsMoreMenu = showsMoreMenu
        self.showsSelect = showsSelect
        self.showsAddMenu = showsAddMenu
        self.showsActionsMenu = showsActionsMenu
    }

    init(_ state: BeaverReactor.State) {
        let hasItems = !state.isEmpty
        self.init(
            showsMoreMenu: hasItems || state.canUndo || state.canRedo,
            showsSelect: hasItems,
            showsAddMenu: true,
            showsActionsMenu: hasItems
        )
    }
}
