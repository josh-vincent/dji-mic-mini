import Foundation

struct FocusedVoiceRoute: Equatable {
    var appName: String
    var action: ShortcutAction
}

struct FocusedAppVoiceRouter {
    typealias LinkedActionResolver = (LinkedShortcut) -> ShortcutAction?

    func resolve(
        bundleIdentifier: String?,
        linkedAction: LinkedActionResolver
    ) -> FocusedVoiceRoute? {
        switch bundleIdentifier {
        case "com.nousresearch.hermes":
            return FocusedVoiceRoute(appName: "Hermes", action: ActionPreset.hermesVoiceMode.action)
        case "com.openai.codex":
            return FocusedVoiceRoute(
                appName: "ChatGPT",
                action: .keyChord(KeyChord(
                    keyCode: 9,
                    modifiers: [.control, .shift],
                    keyLabel: "V"
                ))
            )
        case "com.anthropic.claudefordesktop":
            guard let action = linkedAction(.claudeVoiceDictation), action != .disabled else {
                return nil
            }
            return FocusedVoiceRoute(appName: "Claude", action: action)
        default:
            return nil
        }
    }
}
