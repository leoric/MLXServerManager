import AppKit
import Combine

@MainActor
final class ApplicationLifecycleDelegate: NSObject, NSApplicationDelegate {
    weak var viewModel: AppViewModel? {
        didSet {
            guard viewModel !== oldValue else { return }
            terminationAlerts.observe(viewModel)
        }
    }
    private let terminationAlerts = TerminationAlertPresenter()
    private var isSystemShutdownRequested = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        LoginLaunchWindowSuppressor.shared.launchFinished(
            asLoginItem: LoginLaunchWindowSuppressor.wasLaunchedAsLoginItem
        )
        LoginRelaunchPolicy.update(using: SystemLoginItemService())
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(workspaceWillPowerOff(_:)),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidBecomeMain(_:)),
            name: NSWindow.didBecomeMainNotification,
            object: nil
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        LoginLaunchWindowSuppressor.shared.cancel()
        MainWindowPresenter.restoreDockIconIfNeeded()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isSystemShutdownRequested else {
            return viewModel?.applicationShouldTerminateForSystemShutdownRequested() ?? .terminateNow
        }
        return viewModel?.applicationShouldTerminateRequested() ?? .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Last window closed

    @objc private func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, MainWindowPresenter.isContentWindow(closing) else { return }
        // Evaluate after AppKit has finished closing the window.
        Task { @MainActor [weak self] in
            self?.handleWindowClosed(closing)
        }
    }

    @objc private func windowDidBecomeMain(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, MainWindowPresenter.isContentWindow(window) else { return }
        MainWindowPresenter.restoreDockIconIfNeeded()
    }

    private func handleWindowClosed(_ closing: NSWindow) {
        guard let settings = viewModel?.settings else { return }
        let action = LastWindowCloseAction.resolve(
            backgroundOnLastWindowClose: settings.backgroundOnLastWindowClose,
            showMenuBarIcon: settings.showMenuBarIcon
        )
        guard action == .hideDockIcon else { return }

        guard !MainWindowPresenter.hasOtherContentWindows(excluding: closing) else { return }

        MainWindowPresenter.hideDockIcon()
    }

    @objc private func workspaceWillPowerOff(_ notification: Notification) {
        isSystemShutdownRequested = true
    }
}

/// Shows the quit confirmation and stop failures as application alerts, so they
/// appear whether or not a main window is open.
@MainActor
private final class TerminationAlertPresenter {
    private weak var viewModel: AppViewModel?
    private var subscription: AnyCancellable?
    private var isShowingAlert = false

    func observe(_ viewModel: AppViewModel?) {
        self.viewModel = viewModel
        subscription = viewModel?.$applicationTerminationPhase.sink { [weak self] phase in
            guard let self else { return }
            switch phase {
            case .prompting, .failed:
                // Present after the phase is stored and AppKit has received its reply.
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated { self.presentAlert() }
                }
            case .idle:
                // A system shutdown cancels a pending question.
                if self.isShowingAlert { NSApp.abortModal() }
            case .stopping:
                break
            }
        }
    }

    private func presentAlert() {
        guard let viewModel, !isShowingAlert else { return }
        let strings = AppLocalization(language: viewModel.settings.uiLanguage)
        func t(_ english: String, _ japanese: String) -> String {
            strings.text(english: english, japanese: japanese)
        }

        let alert = NSAlert()
        switch viewModel.applicationTerminationPhase {
        case let .prompting(targets):
            alert.messageText = t("Managed servers are running", "管理サーバーが実行中です")
            alert.informativeText = t(
                "\(targets.count) app-managed server(s) are running. External servers are never stopped by this action.",
                "アプリ管理のサーバーが\(targets.count)件実行中です。この操作で外部サーバーを停止することはありません。"
            )
            alert.addButton(withTitle: t("Stop all and quit", "すべて停止して終了")).hasDestructiveAction = true
            alert.addButton(withTitle: t("Leave servers running and quit", "サーバーを残して終了"))
            alert.addButton(withTitle: strings.text(.cancel)).keyEquivalent = "\u{1b}"
        case let .failed(failures):
            alert.messageText = t("Some managed servers did not stop", "停止できなかった管理サーバーがあります")
            alert.informativeText = failures
                .map { "\($0.target.displayName) (\($0.target.endpoint)): \($0.message)" }
                .joined(separator: "\n")
            alert.addButton(withTitle: t("Close", "閉じる"))
        case .idle, .stopping:
            return
        }

        // The app may be in the background with no window.
        NSApp.activate(ignoringOtherApps: true)
        isShowingAlert = true
        let response = alert.runModal()
        isShowingAlert = false

        switch viewModel.applicationTerminationPhase {
        case .prompting:
            switch response {
            case .alertFirstButtonReturn: viewModel.stopAllManagedServersAndQuitRequested()
            case .alertSecondButtonReturn: viewModel.leaveManagedServersRunningAndQuitRequested()
            case .alertThirdButtonReturn: viewModel.cancelApplicationTerminationRequested()
            default: break
            }
        case .failed:
            viewModel.dismissApplicationTerminationFailure()
        case .idle, .stopping:
            break
        }
    }
}
