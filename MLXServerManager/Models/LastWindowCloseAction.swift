import Foundation

/// What happens when the last main window is closed.
nonisolated enum LastWindowCloseAction: Equatable, Sendable {
    /// Default: the app stays running with its Dock icon.
    case keepInDock
    /// Menu bar icon is on: hide the Dock icon and keep running in the menu bar.
    case hideDockIcon

    static func resolve(backgroundOnLastWindowClose: Bool, showMenuBarIcon: Bool) -> LastWindowCloseAction {
        guard backgroundOnLastWindowClose else { return .keepInDock }
        // Without the icon, the Dock icon is the way back to the app.
        return showMenuBarIcon ? .hideDockIcon : .keepInDock
    }
}
