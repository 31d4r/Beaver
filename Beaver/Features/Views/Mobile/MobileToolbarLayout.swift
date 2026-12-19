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

/// Which Library toolbar controls to show. Kept out of the view, and built on macOS too,
/// so the tests cover it.
///
/// Browse: Select at the top and Add in the workspace toolbar. Selecting: X at the top,
/// Share and Delete at the bottom, and Add hidden.
struct MobileLibraryToolbarLayout: Equatable {
    var showsSelect: Bool
    var showsDismiss: Bool
    var showsShareAndDelete: Bool
    var showsAdd: Bool

    init(isSelecting: Bool) {
        showsSelect = !isSelecting
        showsDismiss = isSelecting
        showsShareAndDelete = isSelecting
        showsAdd = !isSelecting
    }
}
