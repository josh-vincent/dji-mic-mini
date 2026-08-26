import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var preferences: AppPreferences {
        didSet {
            preferences.save()
            if oldValue.selectedDevice != preferences.selectedDevice ||
                oldValue.suppressOriginalVolume != preferences.suppressOriginalVolume ||
                oldValue.isEnabled != preferences.isEnabled {
                restartMonitoring()
            }
        }
    }
    @Published private(set) var receiverConnected = false
    @Published private(set) var hasInputMonitoring = false
    @Published private(set) var hasAccessibility = false
    @Published private(set) var isLearning = false
    @Published private(set) var lastTrigger = "Waiting for the Mic Mini"
    @Published private(set) var errorMessage: String?
    @Published var launchAtLogin = false

    private let monitor = DJIButtonMonitor()
    private let recognizer = PressSequenceRecognizer()
    private let shortcutEmitter = ShortcutEmitter()
    private let appHotkeys = AppHotkeyConfigurationService()
    private let focusedVoiceRouter = FocusedAppVoiceRouter()
    private var permissionTimer: Timer?
    private var workspaceActivationObserver: NSObjectProtocol?
    private var hasStarted = false
    private var pendingFocusedBundleIdentifier: String?

    init() {
        preferences = AppPreferences.load()
        launchAtLogin = LoginItemService.isEnabled

        monitor.onConnectionChanged = { [weak self] connected, device in
            Task { @MainActor in
                guard let self else { return }
                if device == nil || device == self.preferences.selectedDevice || self.isLearning {
                    self.receiverConnected = connected
                    if !connected {
                        self.releaseHeldShortcut(reason: "Receiver disconnected — shortcut released")
                    }
                }
            }
        }
        monitor.onButtonEvent = { [weak self] device, phase in
            MainActor.assumeIsolated {
                self?.handleButtonEvent(from: device, phase: phase)
            }
        }
        monitor.onError = { [weak self] message in
            Task { @MainActor in self?.errorMessage = message }
        }
        recognizer.onSequenceStarted = { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingFocusedBundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            }
        }
        recognizer.onSequence = { [weak self] count in
            MainActor.assumeIsolated {
                guard let self else { return }
                let bundleIdentifier = self.pendingFocusedBundleIdentifier
                self.pendingFocusedBundleIdentifier = nil
                self.runMapping(for: count, focusedBundleIdentifier: bundleIdentifier)
            }
        }
        recognizer.onCancelled = { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingFocusedBundleIdentifier = nil
                self?.lastTrigger = "Button hold ignored — reserved for DJI pairing"
            }
        }

        Task { @MainActor [weak self] in
            self?.start()
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        refreshLinkedShortcuts()
        refreshPermissions()
        restartMonitoring()
        workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.shortcutEmitter.heldChord != nil else { return }
                self.releaseHeldShortcut(reason: "Focus changed — held shortcut released")
            }
        }
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPermissions()
                self?.refreshLinkedShortcuts()
            }
        }
    }

    func requestPermissions() {
        let inputGranted = PermissionService.requestInputMonitoring()
        let postingGranted = PermissionService.requestAccessibility()
        refreshPermissions()
        if !inputGranted {
            PermissionService.openSettings(for: .inputMonitoring)
        } else if !postingGranted {
            PermissionService.openSettings(for: .accessibility)
        }
    }

    func openPermissionSettings(_ kind: PermissionKind) {
        PermissionService.openSettings(for: kind)
    }

    func refreshPermissions() {
        let newInput = PermissionService.hasInputMonitoring
        let newAccessibility = PermissionService.hasAccessibility
        let inputChanged = newInput != hasInputMonitoring
        hasInputMonitoring = newInput
        hasAccessibility = newAccessibility
        if inputChanged, newInput { restartMonitoring() }
    }

    func beginLearning() {
        isLearning = true
        receiverConnected = false
        lastTrigger = "Press the link/shutter button once…"
        errorMessage = nil
        monitor.start(mode: .learning)
    }

    func cancelLearning() {
        isLearning = false
        restartMonitoring()
    }

    func updateMapping(_ mapping: TriggerMapping) {
        guard let index = preferences.mappings.firstIndex(where: { $0.pressCount == mapping.pressCount }) else {
            return
        }
        releaseHeldShortcut(reason: "Mapping changed — shortcut released")
        var updatedMapping = mapping
        if let linked = mapping.linkedShortcut {
            updatedMapping.title = linked.title
            updatedMapping.action = appHotkeys.action(for: linked) ?? linked.fallbackAction
        }
        preferences.mappings[index] = updatedMapping
    }

    func refreshLinkedShortcuts() {
        var updated = preferences
        for index in updated.mappings.indices {
            guard let linked = updated.mappings[index].linkedShortcut else { continue }
            updated.mappings[index].title = linked.title
            updated.mappings[index].action = appHotkeys.action(for: linked) ?? linked.fallbackAction
        }
        if updated != preferences {
            releaseHeldShortcut(reason: "App hotkey changed — held shortcut released")
            preferences = updated
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemService.setEnabled(enabled)
            launchAtLogin = enabled
            errorMessage = nil
        } catch {
            launchAtLogin = LoginItemService.isEnabled
            errorMessage = "Could not update Launch at Login: \(error.localizedDescription)"
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    func shutdown() {
        _ = shortcutEmitter.releaseHeld()
        if let workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationObserver)
            self.workspaceActivationObserver = nil
        }
        monitor.stop()
    }

    private func restartMonitoring() {
        guard !isLearning else { return }
        guard preferences.isEnabled else {
            releaseHeldShortcut(reason: "MicTrigger disabled — shortcut released")
            monitor.stop()
            return
        }
        monitor.start(mode: .active(
            preferences.selectedDevice,
            suppressOriginal: preferences.suppressOriginalVolume
        ))
    }

    private func handleButtonEvent(from device: DeviceIdentity, phase: ButtonPhase) {
        if isLearning, phase == .down {
            preferences.selectedDevice = device
            isLearning = false
            receiverConnected = true
            lastTrigger = "Found \(device.productName) · \(device.identifierSummary)"
            restartMonitoring()
            return
        }

        guard device.vendorID == preferences.selectedDevice.vendorID,
              device.productID == preferences.selectedDevice.productID,
              preferences.isEnabled
        else { return }
        lastTrigger = "Button received — recognizing presses…"
        recognizer.register(phase)
    }

    private func runMapping(for count: Int, focusedBundleIdentifier: String?) {
        guard let configuredMapping = preferences.mappings.first(where: { $0.pressCount == count }) else {
            return
        }
        if shortcutEmitter.heldChord != nil {
            switch shortcutEmitter.completeHeld() {
            case let .released(followUpPerformed):
                lastTrigger = followUpPerformed
                    ? "Held shortcut released → Return"
                    : "Held shortcut released"
            case .releasedWithoutFollowUp:
                lastTrigger = "Held shortcut released · focus changed, Return skipped"
            case .failed:
                lastTrigger = "Could not release held shortcut"
            case .tapped, .held:
                break
            }
            return
        }
        var mapping = configuredMapping
        var requiredFocusedBundleIdentifier: String?
        if mapping.action == .focusedAppVoice {
            guard let route = focusedVoiceRouter.resolve(
                bundleIdentifier: focusedBundleIdentifier,
                linkedAction: { [appHotkeys] in appHotkeys.action(for: $0) }
            ) else {
                lastTrigger = "\(mapping.pressLabel) · No application focused"
                return
            }
            requiredFocusedBundleIdentifier = focusedBundleIdentifier
            mapping.title = route.title
            mapping.action = route.action
            mapping.behavior = route.behavior
            mapping.releaseFollowUp = route.releaseFollowUp
        }
        guard mapping.action != .disabled else {
            lastTrigger = "\(mapping.pressLabel) · No action"
            return
        }
        if !hasAccessibility {
            _ = PermissionService.requestAccessibility()
            refreshPermissions()
            guard hasAccessibility else {
                lastTrigger = "\(mapping.pressLabel) blocked — approve MicTrigger in Accessibility"
                PermissionService.openSettings(for: .accessibility)
                return
            }
        }

        let emitted = shortcutEmitter.emit(
            mapping.action,
            behavior: mapping.behavior,
            releaseFollowUp: mapping.releaseFollowUp,
            emissionGuard: {
                guard let requiredFocusedBundleIdentifier else { return true }
                return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == requiredFocusedBundleIdentifier
            }
        )
        switch emitted {
        case .tapped:
            lastTrigger = "\(mapping.pressLabel) → \(mapping.title)"
        case .held:
            lastTrigger = "\(mapping.title) held — press once again to release"
        case let .released(followUpPerformed):
            lastTrigger = followUpPerformed
                ? "Held shortcut released → Return"
                : "Held shortcut released"
        case .releasedWithoutFollowUp:
            lastTrigger = "Held shortcut released · focus changed, Return skipped"
        case .failed:
            lastTrigger = "Could not send \(mapping.action.display)"
        }
    }

    private func releaseHeldShortcut(reason: String) {
        guard shortcutEmitter.heldChord != nil else { return }
        if shortcutEmitter.releaseHeld() {
            lastTrigger = reason
        } else {
            lastTrigger = "Could not release held shortcut"
        }
    }
}
