import CoreGraphics
import Foundation

enum ShortcutEmission: Equatable {
    case tapped
    case held
    case released(followUpPerformed: Bool)
    case releasedWithoutFollowUp
    case failed
}

final class ShortcutEmitter {
    typealias EventPoster = (CGKeyCode, CGEventFlags, Bool) -> Bool

    private(set) var heldChord: KeyChord?
    private var heldReleaseFollowUp: ReleaseFollowUp = .none
    private var heldEmissionGuard: (() -> Bool)?
    private let permissionCheck: () -> Bool
    private let eventPoster: EventPoster

    init(
        permissionCheck: @escaping () -> Bool = { PermissionService.hasAccessibility },
        eventPoster: EventPoster? = nil
    ) {
        self.permissionCheck = permissionCheck
        self.eventPoster = eventPoster ?? Self.postKeyEvent
    }

    deinit {
        releaseHeld()
    }

    @discardableResult
    func emit(
        _ action: ShortcutAction,
        behavior: TriggerBehavior,
        releaseFollowUp: ReleaseFollowUp = .none,
        emissionGuard: @escaping () -> Bool = { true }
    ) -> ShortcutEmission {
        if heldChord != nil {
            return completeHeld()
        }

        guard permissionCheck() else { return .failed }
        guard emissionGuard() else { return .failed }

        if behavior == .toggleHold, case let .keyChord(chord) = action {
            guard postKey(code: chord.keyCode, flags: chord.modifiers.cgEventFlags, keyDown: true) else {
                return .failed
            }
            heldChord = chord
            heldReleaseFollowUp = releaseFollowUp
            heldEmissionGuard = emissionGuard
            return .held
        }

        switch action {
        case let .keyChord(chord):
            return postTap(code: chord.keyCode, flags: chord.modifiers.cgEventFlags) ? .tapped : .failed
        case let .modifierTaps(key, count):
            for index in 0..<max(1, count) {
                guard postModifier(key) else { return .failed }
                if index < count - 1 {
                    Thread.sleep(forTimeInterval: 0.055)
                }
            }
            return .tapped
        case .focusedAppVoice:
            return .failed
        case .disabled:
            return .tapped
        }
    }

    @discardableResult
    func releaseHeld() -> Bool {
        guard let chord = heldChord else { return true }
        let released = postKey(code: chord.keyCode, flags: chord.modifiers.cgEventFlags, keyDown: false)
        if released {
            heldChord = nil
            heldReleaseFollowUp = .none
            heldEmissionGuard = nil
        }
        return released
    }

    func completeHeld() -> ShortcutEmission {
        let releaseFollowUp = heldReleaseFollowUp
        let emissionGuard = heldEmissionGuard
        guard releaseHeld() else { return .failed }

        switch releaseFollowUp {
        case .none:
            return .released(followUpPerformed: false)
        case .pressReturn:
            guard emissionGuard?() != false else { return .releasedWithoutFollowUp }
            // Give the target app a moment to process the shortcut release first.
            Thread.sleep(forTimeInterval: 0.12)
            guard emissionGuard?() != false else { return .releasedWithoutFollowUp }
            return postTap(code: 36, flags: [])
                ? .released(followUpPerformed: true)
                : .failed
        }
    }

    private func postTap(code: CGKeyCode, flags: CGEventFlags) -> Bool {
        guard postKey(code: code, flags: flags, keyDown: true) else { return false }
        return postKey(code: code, flags: flags, keyDown: false)
    }

    private func postKey(code: CGKeyCode, flags: CGEventFlags, keyDown: Bool) -> Bool {
        eventPoster(code, flags, keyDown)
    }

    private static func postKeyEvent(code: CGKeyCode, flags: CGEventFlags, keyDown: Bool) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: keyDown)
        else { return false }

        event.flags = flags
        event.post(tap: .cgSessionEventTap)
        return true
    }

    private func postModifier(_ key: ModifierKey) -> Bool {
        guard postKey(code: key.keyCode, flags: key.flag, keyDown: true) else { return false }
        Thread.sleep(forTimeInterval: 0.035)
        return postKey(code: key.keyCode, flags: [], keyDown: false)
    }
}
