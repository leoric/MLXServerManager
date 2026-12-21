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
