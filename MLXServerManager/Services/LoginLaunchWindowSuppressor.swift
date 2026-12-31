import AppKit
import SwiftUI

/// Closes the main window that SwiftUI opens when macOS starts the app at login,
/// so that only the menu bar icon remains.
///
/// The window can be attached before or after the launch is identified, so both orders work.
@MainActor
final class LoginLaunchWindowSuppressor {
    static let shared = LoginLaunchWindowSuppressor()

    /// `nil` until the app has finished launching.
    private var isSuppressing: Bool?
    private let windows = NSHashTable<NSWindow>.weakObjects()
    private let close: @MainActor (NSWindow) -> Void

    init(close: @escaping @MainActor (NSWindow) -> Void = LoginLaunchWindowSuppressor.closeToMenuBar) {
        self.close = close
    }

    static var wasLaunchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func launchFinished(asLoginItem: Bool) {
        // The user may already have asked for the window.
        guard isSuppressing == nil else { return }
        isSuppressing = asLoginItem
        if asLoginItem {
            windows.allObjects.forEach(close)
        }
        windows.removeAllObjects()
    }

    /// Call only for main windows of an app that is set to start hidden at login.
    func windowAttached(_ window: NSWindow) {
        switch isSuppressing {
        case .none: windows.add(window)
        case .some(true): close(window)
        case .some(false): break
        }
    }

    /// The user asked for the window: stop closing it.
    func cancel() {
        isSuppressing = false
        windows.removeAllObjects()
    }

    private static func closeToMenuBar(_ window: NSWindow) {
        window.alphaValue = 0
        // A window cannot be closed while it is still being set up.
        DispatchQueue.main.async {
            window.close()
            window.alphaValue = 1
            MainWindowPresenter.hideDockIcon()
        }
    }
}

/// Hands the hosting window to the suppressor.
struct LoginLaunchWindowReader: NSViewRepresentable {
    let startsHidden: Bool

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.startsHidden = startsHidden
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        var startsHidden = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard startsHidden, let window else { return }
            LoginLaunchWindowSuppressor.shared.windowAttached(window)
        }
    }
}
