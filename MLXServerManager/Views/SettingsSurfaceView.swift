import AppKit
import SwiftUI

struct SettingsSurfaceView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var draftSettings: AppSettings = .defaults
    @State private var savedSettingsSnapshot: AppSettings = .defaults

    @State private var draftLaunchAtLogin = false
    @State private var savedLaunchAtLogin = false
    @State private var launchAtLoginError: String?

    private var hasUnsavedChanges: Bool {
        draftSettings != savedSettingsSnapshot || draftLaunchAtLogin != savedLaunchAtLogin
    }

    var body: some View {
        SettingsPanelView(
            mlxExecutablePath: $draftSettings.mlxServerExecutablePath,
            rapidMLXExecutablePath: $draftSettings.rapidMLXExecutablePath,
            defaultHost: $draftSettings.defaultHost,
            defaultPort: $draftSettings.defaultPort,
            apiKeyPlaceholder: $draftSettings.apiKeyPlaceholder,
            hermesConfigPath: $draftSettings.hermesConfigPath,
            downloadSaveDirectory: $draftSettings.downloadSaveDirectory,
            maxConcurrentModelDownloads: $draftSettings.maxConcurrentModelDownloads,
            language: $draftSettings.uiLanguage,
            appearance: $draftSettings.uiAppearance,
            launchAtLogin: $draftLaunchAtLogin,
            launchAtLoginRequiresApproval: savedLaunchAtLogin && viewModel.loginItemService.requiresApproval,
            launchAtLoginError: launchAtLoginError,
            showMenuBarIcon: $draftSettings.showMenuBarIcon,
            backgroundOnLastWindowClose: $draftSettings.backgroundOnLastWindowClose,
            settingsDirectoryPath: viewModel.settingsDirectoryPath,
            runtimeReadinessState: viewModel.runtimeReadinessViewState,
            runtimeSetupAssistantState: viewModel.runtimeSetupAssistantViewState,
            runtimeCompatibilityState: viewModel.runtimeCompatibilityViewState,
            registeredModelHealthState: viewModel.registeredModelHealthViewState,
            hasUnsavedChanges: hasUnsavedChanges,
            onRefreshRuntimeReadiness: {
                viewModel.refreshRuntimeReadinessRequested(settings: draftSettings)
            },
            onCancelRuntimeReadiness: {
                viewModel.cancelRuntimeReadinessRequested(settings: draftSettings)
            },
            onDiscoverRuntimeCandidates: {
                viewModel.discoverRuntimeCandidatesRequested(settings: draftSettings)
            },
            onCancelRuntimeCandidateDiscovery: viewModel.cancelRuntimeCandidateDiscoveryRequested,
            onApplyRuntimeCandidate: applyRuntimeCandidate,
            onRefreshRuntimeCompatibility: {
                viewModel.refreshRuntimeCompatibilityRequested(settings: draftSettings)
            },
            onCancelRuntimeCompatibility: viewModel.cancelRuntimeCompatibilityRequested,
            onRefreshRegisteredModelHealth: viewModel.refreshRegisteredModelHealthRequested,
            onCancelRegisteredModelHealth: viewModel.cancelRegisteredModelHealthRequested,
            onOpenOperationalReadiness: viewModel.openOperationalReadinessRequested,
            onOpenOperationsCenter: viewModel.openOperationsCenterRequested,
            onDiscard: discardDraftSettings,
            onSave: saveDraftSettings
        )
        .accessibilityIdentifier("settings-surface")
        .onAppear(perform: resetDraftFromSavedSettings)
        .onDisappear(perform: discardDraftSettings)
        .onChange(of: draftSettings.uiLanguage) { _, _ in
            applyLanguagePreview()
        }
        // Login items can be changed in System Settings while the app is running.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if draftLaunchAtLogin == savedLaunchAtLogin {
                reloadLaunchAtLogin()
            }
        }
    }

    private func resetDraftFromSavedSettings() {
        savedSettingsSnapshot = viewModel.settings
        draftSettings = viewModel.settings
        launchAtLoginError = nil
        reloadLaunchAtLogin()
    }

    private func reloadLaunchAtLogin() {
        savedLaunchAtLogin = viewModel.loginItemService.isRegistered
        draftLaunchAtLogin = savedLaunchAtLogin
    }

    private func discardDraftSettings() {
        draftSettings = savedSettingsSnapshot
        viewModel.settings = savedSettingsSnapshot
        draftLaunchAtLogin = savedLaunchAtLogin
    }

    private func applyLanguagePreview() {
        viewModel.settings.uiLanguage = draftSettings.uiLanguage
    }

    private func applyRuntimeCandidate(_ candidate: RuntimeSetupCandidate) {
        switch candidate.backend {
        case .mlxLM:
            draftSettings.mlxServerExecutablePath = candidate.executablePath
        case .rapidMLX:
            draftSettings.rapidMLXExecutablePath = candidate.executablePath
        }
    }

    private func saveDraftSettings() {
        if viewModel.saveSettingsRequested(draftSettings) {
            savedSettingsSnapshot = draftSettings
            launchAtLoginError = viewModel.launchAtLoginChangeRequested(draftLaunchAtLogin)
            reloadLaunchAtLogin()
        } else {
            viewModel.settings = savedSettingsSnapshot
        }
    }
}
