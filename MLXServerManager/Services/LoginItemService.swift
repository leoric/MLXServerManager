import AppKit
import ServiceManagement

/// Registration of the app as a macOS login item.
protocol LoginItemManaging {
    /// True when the app is registered, including while macOS still waits for the user's approval.
    var isRegistered: Bool { get }
    var requiresApproval: Bool { get }
    func setRegistered(_ isRegistered: Bool) throws
}

/// The system is the source of truth: the user can change login items in System Settings,
/// so this value is read from `SMAppService` and never copied into `AppSettings`.
struct SystemLoginItemService: LoginItemManaging {
    var isRegistered: Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    var requiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    func setRegistered(_ isRegistered: Bool) throws {
        if isRegistered {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// An app that is running at logout or restart can be reopened by macOS ("Reopen windows when
/// logging back in"). That launch is not marked as a login item launch, so it shows the window.
/// While the login item is active, leave starting the app at login to the login item alone.
@MainActor
enum LoginRelaunchPolicy {
    /// AppKit counts these calls, so each disable is paired with at most one enable.
    private static var isRelaunchDisabled = false

    static func update(using service: any LoginItemManaging) {
        // An item still waiting for approval does not start the app.
        let shouldDisable = service.isRegistered && !service.requiresApproval
        guard shouldDisable != isRelaunchDisabled else { return }
        isRelaunchDisabled = shouldDisable
        if shouldDisable {
            NSApplication.shared.disableRelaunchOnLogin()
        } else {
            NSApplication.shared.enableRelaunchOnLogin()
        }
    }
}
