import AppKit
import XCTest
@testable import MLXServerManager

@MainActor
final class LaunchAtLoginTests: XCTestCase {
    private func window() -> NSWindow {
        NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
    }

    func testLoginLaunchClosesWindowAttachedBeforeOrAfterLaunchFinished() {
        var closed: [NSWindow] = []
        let suppressor = LoginLaunchWindowSuppressor { closed.append($0) }
        let early = window()
        let late = window()

        suppressor.windowAttached(early)
        XCTAssertTrue(closed.isEmpty)
        suppressor.launchFinished(asLoginItem: true)
        suppressor.windowAttached(late)

        XCTAssertEqual(closed, [early, late])
    }

    func testNormalLaunchAndCancelKeepWindows() {
        var closed: [NSWindow] = []
        let normal = LoginLaunchWindowSuppressor { closed.append($0) }
        normal.launchFinished(asLoginItem: false)
        normal.windowAttached(window())

        let cancelled = LoginLaunchWindowSuppressor { closed.append($0) }
        cancelled.launchFinished(asLoginItem: true)
        cancelled.cancel()
        cancelled.windowAttached(window())

        XCTAssertTrue(closed.isEmpty)
    }
}
