import Foundation

struct FocusedVoiceRoute: Equatable {
    var title: String
    var action: ShortcutAction
    var behavior: TriggerBehavior = .tap
    var releaseFollowUp: ReleaseFollowUp = .none
}

struct FocusedAppVoiceRouter {
    typealias LinkedActionResolver = (LinkedShortcut) -> ShortcutAction?

    func resolve(
        bundleIdentifier: String?,
        linkedAction: LinkedActionResolver
    ) -> FocusedVoiceRoute? {
        switch bundleIdentifier {
        case "com.nousresearch.hermes":
            return FocusedVoiceRoute(title: "Hermes Voice", action: ActionPreset.hermesVoiceMode.action)
        case "com.openai.codex":
            let configuredAction = linkedAction(.codexHoldToDictate)
            return FocusedVoiceRoute(
                title: "Codex Hold to Dictate",
                action: codexHoldAction(configuredAction),
                behavior: .toggleHold,
                releaseFollowUp: .pressReturn
            )
        case "com.anthropic.claudefordesktop":
            let configuredAction = linkedAction(.claudeVoiceDictation)
            let action = configuredAction ?? ActionPreset.macOSDictation.action
            return FocusedVoiceRoute(
                title: action == ActionPreset.macOSDictation.action
                    ? "Claude · macOS Dictation"
                    : "Claude Voice Dictation",
                action: action
            )
        default:
            guard bundleIdentifier != nil else { return nil }
            return FocusedVoiceRoute(
                title: "macOS Dictation",
                action: ActionPreset.macOSDictation.action
            )
        }
    }

    private func codexHoldAction(_ configuredAction: ShortcutAction?) -> ShortcutAction {
        guard let configuredAction else {
            return LinkedShortcut.codexHoldToDictate.fallbackAction
        }
        guard case let .keyChord(chord) = configuredAction else { return .disabled }
        guard !ModifierKey.allCases.map(\.keyCode).contains(chord.keyCode) else {
            return .disabled
        }
        return configuredAction
    }
}
