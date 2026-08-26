import XCTest
@testable import MicTrigger

final class ModelTests: XCTestCase {
    @MainActor
    func testUpdateControllerDoesNotCheckWhenUnavailable() {
        var checks = 0
        let controller = UpdateController(
            canCheckForUpdates: false,
            checkAction: { checks += 1 }
        )

        controller.checkForUpdates()

        XCTAssertEqual(checks, 0)
    }

    @MainActor
    func testUpdateControllerChecksWhenAvailable() {
        var checks = 0
        let controller = UpdateController(
            canCheckForUpdates: true,
            checkAction: { checks += 1 }
        )

        controller.checkForUpdates()

        XCTAssertEqual(checks, 1)
    }

    func testUpdateConfigurationRequiresFeedURLAndPublicKey() {
        XCTAssertFalse(UpdateController.isConfigured(infoDictionary: nil))
        XCTAssertFalse(UpdateController.isConfigured(infoDictionary: [
            "SUFeedURL": "https://example.com/appcast.xml",
        ]))
        XCTAssertFalse(UpdateController.isConfigured(infoDictionary: [
            "SUPublicEDKey": "187xpDyPXXdL8VbSOvNGKu5alS306sJ2LYhhbgSV+KA=",
        ]))
        XCTAssertFalse(UpdateController.isConfigured(infoDictionary: [
            "SUFeedURL": "http://example.com/appcast.xml",
            "SUPublicEDKey": "187xpDyPXXdL8VbSOvNGKu5alS306sJ2LYhhbgSV+KA=",
        ]))
        XCTAssertFalse(UpdateController.isConfigured(infoDictionary: [
            "SUFeedURL": "not a URL",
            "SUPublicEDKey": "187xpDyPXXdL8VbSOvNGKu5alS306sJ2LYhhbgSV+KA=",
        ]))
        XCTAssertFalse(UpdateController.isConfigured(infoDictionary: [
            "SUFeedURL": "https://example.com/appcast.xml",
            "SUPublicEDKey": "not-a-public-key",
        ]))
        XCTAssertTrue(UpdateController.isConfigured(infoDictionary: [
            "SUFeedURL": "https://example.com/appcast.xml",
            "SUPublicEDKey": "187xpDyPXXdL8VbSOvNGKu5alS306sJ2LYhhbgSV+KA=",
        ]))
    }

    func testAccessibilityTrustIsRecognizedWhenAXGrantsBeforeEventPreflightRefreshes() {
        XCTAssertTrue(PermissionService.accessibilityGranted(
            axTrusted: true,
            postEventAccess: false
        ))
    }

    func testDefaultMappingsCoverSingleDoubleAndTriplePresses() {
        XCTAssertEqual(TriggerMapping.defaults.map(\.pressCount), [1, 2, 3])
        XCTAssertEqual(TriggerMapping.defaults[0].action, .focusedAppVoice)
        XCTAssertEqual(TriggerMapping.defaults[0].behavior, .tap)
        XCTAssertEqual(TriggerMapping.defaults[0].releaseFollowUp, .none)
        XCTAssertNil(TriggerMapping.defaults[0].linkedShortcut)
        XCTAssertEqual(TriggerMapping.defaults[1].action.display, "⌥  ⌥")
        XCTAssertEqual(TriggerMapping.defaults[2].action.display, "fn  fn")
    }

    func testPreferencesRoundTrip() throws {
        let suite = "MicTriggerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var preferences = AppPreferences()
        preferences.isEnabled = false
        preferences.selectedDevice = DeviceIdentity(vendorID: 12, productID: 34, productName: "Test")
        preferences.save(to: defaults)

        XCTAssertEqual(AppPreferences.load(from: defaults), preferences)
    }

    func testPresetRecognition() {
        XCTAssertEqual(ActionPreset.matching(TriggerMapping.defaults[0]), .focusedAppVoice)
        XCTAssertEqual(ActionPreset.matching(TriggerMapping(
            pressCount: 2,
            title: "Wispr",
            action: ActionPreset.wisprOptionDouble.action
        )), .wisprOptionDouble)
        XCTAssertEqual(
            ActionPreset.matching(TriggerMapping(
                pressCount: 3,
                title: "Custom",
                action: .keyChord(KeyChord(keyCode: 0, modifiers: [.command], keyLabel: "A"))
            )),
            .custom
        )
    }

    func testHermesVoiceModePresetUsesDefaultRecordKey() {
        XCTAssertEqual(ActionPreset.hermesVoiceMode.title, "Hermes Voice Mode")
        XCTAssertEqual(ActionPreset.hermesVoiceMode.action.display, "⌃B")
        guard case let .keyChord(chord) = ActionPreset.hermesVoiceMode.action else {
            return XCTFail("Hermes Voice Mode should emit a key chord")
        }
        XCTAssertEqual(chord.keyCode, 11)
        XCTAssertEqual(chord.modifiers, [.control])
        XCTAssertEqual(ActionPreset.hermesVoiceMode.defaultBehavior, .tap)
        XCTAssertNil(ActionPreset.hermesVoiceMode.linkedShortcut)
        XCTAssertEqual(
            ActionPreset.matching(TriggerMapping(
                pressCount: 1,
                title: "Hermes Voice Mode",
                action: ActionPreset.hermesVoiceMode.action
            )),
            .hermesVoiceMode
        )
    }

    func testFocusedVoiceRoutesHermesToItsCurrentComposer() throws {
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.nousresearch.hermes",
            linkedAction: { _ in nil }
        ))

        XCTAssertEqual(route.title, "Hermes Voice")
        XCTAssertEqual(route.action, ActionPreset.hermesVoiceMode.action)
    }

    func testFocusedVoiceRoutesCodexUsingItsConfiguredHoldToDictateShortcut() throws {
        let codexAction = ShortcutAction.keyChord(KeyChord(
            keyCode: 2,
            modifiers: [.control, .shift],
            keyLabel: "D"
        ))
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.openai.codex",
            linkedAction: { linked in
                linked == .codexHoldToDictate ? codexAction : nil
            }
        ))

        XCTAssertEqual(route.title, "Codex Hold to Dictate")
        XCTAssertEqual(route.action, codexAction)
        XCTAssertEqual(route.behavior, .toggleHold)
        XCTAssertEqual(route.releaseFollowUp, .pressReturn)
    }

    func testFocusedVoiceUsesDefaultCodexHoldWhenConfigurationIsMissing() throws {
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.openai.codex",
            linkedAction: { _ in nil }
        ))

        XCTAssertEqual(route.action, LinkedShortcut.codexHoldToDictate.fallbackAction)
        XCTAssertEqual(route.behavior, .toggleHold)
        XCTAssertEqual(route.releaseFollowUp, .pressReturn)
    }

    func testFocusedVoiceHonorsDisabledCodexHoldConfiguration() throws {
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.openai.codex",
            linkedAction: { _ in .disabled }
        ))

        XCTAssertEqual(route.action, .disabled)
    }

    func testFocusedVoiceRejectsModifierOnlyCodexHoldConfiguration() throws {
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.openai.codex",
            linkedAction: { _ in .modifierTaps(key: .control, count: 1) }
        ))

        XCTAssertEqual(route.action, .disabled)
    }

    func testFocusedVoiceRejectsMultiModifierOnlyCodexHoldConfiguration() throws {
        let modifierOnlyAction = try XCTUnwrap(
            ElectronAcceleratorParser.action(from: "Ctrl+Shift")
        )
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.openai.codex",
            linkedAction: { _ in modifierOnlyAction }
        ))

        XCTAssertEqual(route.action, .disabled)
    }

    func testFocusedVoiceRoutesClaudeUsingItsConfiguredDictationShortcut() throws {
        let claudeAction = ShortcutAction.modifierTaps(key: .capsLock, count: 1)
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.anthropic.claudefordesktop",
            linkedAction: { linked in
                linked == .claudeVoiceDictation ? claudeAction : nil
            }
        ))

        XCTAssertEqual(route.title, "Claude Voice Dictation")
        XCTAssertEqual(route.action, claudeAction)
    }

    func testFocusedVoiceHonorsDisabledClaudeVoiceConfiguration() throws {
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.anthropic.claudefordesktop",
            linkedAction: { _ in .disabled }
        ))

        XCTAssertEqual(route.title, "Claude Voice Dictation")
        XCTAssertEqual(route.action, .disabled)
    }

    func testFocusedVoiceUsesMacOSDictationWhenClaudeConfigurationIsMissing() throws {
        let route = try XCTUnwrap(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: "com.anthropic.claudefordesktop",
            linkedAction: { _ in nil }
        ))

        XCTAssertEqual(route.title, "Claude · macOS Dictation")
        XCTAssertEqual(route.action, ActionPreset.macOSDictation.action)
    }

    func testFocusedVoiceUsesMacOSDictationForOtherFocusedApps() throws {
        let bundleIdentifiers = [
            "com.apple.MobileSMS",
            "net.whatsapp.WhatsApp",
            "com.hnc.Discord",
            "org.mozilla.firefox",
            "com.apple.Safari",
            "com.google.Chrome",
        ]

        for bundleIdentifier in bundleIdentifiers {
            let route = try XCTUnwrap(
                FocusedAppVoiceRouter().resolve(
                    bundleIdentifier: bundleIdentifier,
                    linkedAction: { _ in nil }
                ),
                "Expected focused voice routing for \(bundleIdentifier)"
            )
            XCTAssertEqual(route.title, "macOS Dictation")
            XCTAssertEqual(route.action, ActionPreset.macOSDictation.action)
            XCTAssertEqual(route.behavior, .tap)
            XCTAssertEqual(route.releaseFollowUp, .none)
        }
    }

    func testFocusedVoiceDoesNothingWithoutAFocusedApplication() {
        XCTAssertNil(FocusedAppVoiceRouter().resolve(
            bundleIdentifier: nil,
            linkedAction: { _ in nil }
        ))
    }

    func testFocusedAppVoicePresetIsContextual() {
        XCTAssertEqual(ActionPreset.focusedAppVoice.title, "Focused App Voice")
        XCTAssertEqual(ActionPreset.focusedAppVoice.action, .focusedAppVoice)
        XCTAssertEqual(ActionPreset.focusedAppVoice.action.display, "Focused app")
        XCTAssertEqual(ActionPreset.focusedAppVoice.defaultBehavior, .tap)
    }

    func testElectronAcceleratorParser() {
        XCTAssertEqual(
            ElectronAcceleratorParser.action(from: "Ctrl+Shift+D")?.display,
            "⌃⇧D"
        )
        XCTAssertEqual(
            ElectronAcceleratorParser.action(from: "CmdOrCtrl+Shift+V")?.display,
            "⇧⌘V"
        )
        XCTAssertEqual(
            ElectronAcceleratorParser.action(from: "Alt+Space")?.display,
            "⌥SPACE"
        )
    }

    func testReadsCodexDesktopKeybindings() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MicTriggerCodexTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let codexURL = directory.appendingPathComponent("keybindings.json")
        try """
        [
          {"command":"globalDictationHold","key":"Ctrl+Shift+D"},
          {"command":"realtimeVoice","key":"Ctrl+Shift+V"},
          {"command":"globalDictationToggle","key":null}
        ]
        """.data(using: .utf8)!.write(to: codexURL)

        let service = AppHotkeyConfigurationService(
            codexKeybindingsURL: codexURL,
            claudeConfigURL: directory.appendingPathComponent("missing-claude.json")
        )
        XCTAssertEqual(service.action(for: .codexHoldToDictate)?.display, "⌃⇧D")
        XCTAssertEqual(service.action(for: .codexVoiceChat)?.display, "⌃⇧V")
        XCTAssertEqual(service.action(for: .codexToggleDictation), .disabled)
    }

    func testReadsClaudeDesktopShortcuts() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MicTriggerClaudeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let claudeURL = directory.appendingPathComponent("config.json")
        try """
        {
          "preferences": {
            "quickEntryShortcut": {"accelerator":"Alt+Space"},
            "quickEntryDictationShortcut": "capslock"
          }
        }
        """.data(using: .utf8)!.write(to: claudeURL)

        let service = AppHotkeyConfigurationService(
            codexKeybindingsURL: directory.appendingPathComponent("missing-codex.json"),
            claudeConfigURL: claudeURL
        )
        XCTAssertEqual(service.action(for: .claudeQuickEntry)?.display, "⌥SPACE")
        XCTAssertEqual(service.action(for: .claudeVoiceDictation)?.display, "⇪")
    }

    func testTriplePressFinishesImmediately() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerTests")
        let recognizer = PressSequenceRecognizer(interval: 5, queue: queue)
        let expectation = expectation(description: "sequence")
        var received = 0
        recognizer.onSequence = {
            received = $0
            expectation.fulfill()
        }

        queue.async {
            recognizer.register(.down, at: 0)
            recognizer.register(.up, at: 0.1)
            recognizer.register(.down, at: 0.2)
            recognizer.register(.up, at: 0.3)
            recognizer.register(.down, at: 0.4)
            recognizer.register(.up, at: 0.5)
        }

        wait(for: [expectation], timeout: 1)
        XCTAssertEqual(received, 3)
    }

    func testPressIsCountedOnlyAfterRelease() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerReleaseTests")
        let recognizer = PressSequenceRecognizer(interval: 5, maximumTapDuration: 1, queue: queue)
        var received: [Int] = []
        recognizer.onSequence = { received.append($0) }

        queue.sync {
            recognizer.register(.down, at: 0)
            recognizer.flush()
            XCTAssertTrue(received.isEmpty)

            recognizer.register(.up, at: 0.2)
            recognizer.flush()
        }

        XCTAssertEqual(received, [1])
    }

    func testRepeatedDownReportsCountAsOneTap() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerRepeatTests")
        let recognizer = PressSequenceRecognizer(interval: 5, maximumTapDuration: 1, queue: queue)
        var received: [Int] = []
        recognizer.onSequence = { received.append($0) }

        queue.sync {
            recognizer.register(.down, at: 0)
            recognizer.register(.down, at: 0.1)
            recognizer.register(.up, at: 0.2)
            recognizer.flush()
        }

        XCTAssertEqual(received, [1])
    }

    func testLongHoldCancelsPendingTapSequence() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerHoldTests")
        let recognizer = PressSequenceRecognizer(interval: 5, maximumTapDuration: 0.5, queue: queue)
        var received: [Int] = []
        var cancelled = false
        recognizer.onSequence = { received.append($0) }
        recognizer.onCancelled = { cancelled = true }

        queue.sync {
            recognizer.register(.down, at: 0)
            recognizer.register(.up, at: 0.1)
            recognizer.register(.down, at: 0.2)
            recognizer.register(.up, at: 1)
            recognizer.flush()
        }

        XCTAssertTrue(cancelled)
        XCTAssertTrue(received.isEmpty)
    }

    func testAutoRepeatAfterHoldTimeoutRemainsIgnoredUntilRelease() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerExpiredHoldTests")
        let recognizer = PressSequenceRecognizer(interval: 5, maximumTapDuration: 0.01, queue: queue)
        let cancelled = expectation(description: "hold cancelled")
        var received: [Int] = []
        recognizer.onSequence = { received.append($0) }
        recognizer.onCancelled = { cancelled.fulfill() }

        queue.sync {
            recognizer.register(.down, at: 0)
        }
        wait(for: [cancelled], timeout: 1)

        queue.sync {
            recognizer.register(.down, at: 1)
            recognizer.register(.up, at: 1.001)
            recognizer.flush()
        }

        XCTAssertTrue(received.isEmpty)
    }

    func testSequenceStartIsReportedOnlyForAnAcceptedNewSequence() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerStartTests")
        let recognizer = PressSequenceRecognizer(interval: 5, maximumTapDuration: 0.01, queue: queue)
        let cancelled = expectation(description: "hold cancelled")
        var starts = 0
        recognizer.onSequenceStarted = { starts += 1 }
        recognizer.onCancelled = { cancelled.fulfill() }

        queue.sync {
            recognizer.register(.down, at: 0)
            recognizer.register(.down, at: 0.001)
        }
        wait(for: [cancelled], timeout: 1)

        queue.sync {
            recognizer.register(.down, at: 1)
            recognizer.register(.up, at: 1.001)
            recognizer.register(.down, at: 2)
        }

        XCTAssertEqual(starts, 2)
    }

    func testSequenceCallbacksOwnTargetsSynchronouslyAcrossBackToBackSequences() {
        let queue = DispatchQueue(label: "PressSequenceRecognizerContextTests")
        let recognizer = PressSequenceRecognizer(interval: 5, maximumTapDuration: 1, queue: queue)
        var nextTarget = "Hermes"
        var pendingTarget: String?
        var receivedTargets: [String?] = []
        recognizer.onSequenceStarted = { pendingTarget = nextTarget }
        recognizer.onSequence = { _ in
            receivedTargets.append(pendingTarget)
            pendingTarget = nil
        }

        queue.sync {
            for index in 0..<3 {
                let timestamp = Double(index) * 0.2
                recognizer.register(.down, at: timestamp)
                recognizer.register(.up, at: timestamp + 0.1)
            }
            nextTarget = "Claude"
            recognizer.register(.down, at: 1)
            recognizer.register(.up, at: 1.1)
            recognizer.flush()
        }

        XCTAssertEqual(receivedTargets, ["Hermes", "Claude"])
    }

    func testLegacyCodexMappingMigratesToToggleHold() throws {
        let legacyJSON = """
        {
          "pressCount": 1,
          "title": "Codex Dictate",
          "action": {
            "keyChord": {
              "_0": {
                "keyCode": 2,
                "modifiers": 10,
                "keyLabel": "D"
              }
            }
          }
        }
        """.data(using: .utf8)!

        let mapping = try JSONDecoder().decode(TriggerMapping.self, from: legacyJSON)
        XCTAssertEqual(mapping.behavior, .toggleHold)
        XCTAssertEqual(mapping.releaseFollowUp, .pressReturn)
    }

    func testToggleHoldPostsDownThenUpAcrossTwoPresses() {
        var events: [(CGKeyCode, CGEventFlags, Bool)] = []
        let emitter = ShortcutEmitter(
            permissionCheck: { true },
            eventPoster: { code, flags, isDown in
                events.append((code, flags, isDown))
                return true
            }
        )

        XCTAssertEqual(emitter.emit(ActionPreset.codexDictate.action, behavior: .toggleHold), .held)
        XCTAssertNotNil(emitter.heldChord)
        XCTAssertEqual(
            emitter.emit(ActionPreset.codexDictate.action, behavior: .toggleHold),
            .released(followUpPerformed: false)
        )
        XCTAssertNil(emitter.heldChord)
        XCTAssertEqual(events.map(\.2), [true, false])
        XCTAssertEqual(events.map(\.0), [2, 2])
    }

    func testReturnFollowUpRunsAfterHeldShortcutRelease() {
        var events: [(CGKeyCode, Bool)] = []
        let emitter = ShortcutEmitter(
            permissionCheck: { true },
            eventPoster: { code, _, isDown in
                events.append((code, isDown))
                return true
            }
        )

        XCTAssertEqual(
            emitter.emit(
                ActionPreset.codexDictate.action,
                behavior: .toggleHold,
                releaseFollowUp: .pressReturn
            ),
            .held
        )
        XCTAssertEqual(
            emitter.emit(
                ActionPreset.codexDictate.action,
                behavior: .toggleHold,
                releaseFollowUp: .pressReturn
            ),
            .released(followUpPerformed: true)
        )
        XCTAssertEqual(events.map(\.0), [2, 2, 36, 36])
        XCTAssertEqual(events.map(\.1), [true, false, true, false])
    }

    func testFocusChangeReleasesHeldShortcutWithoutSendingReturn() {
        var focusMatches = true
        var events: [(CGKeyCode, Bool)] = []
        let emitter = ShortcutEmitter(
            permissionCheck: { true },
            eventPoster: { code, _, isDown in
                events.append((code, isDown))
                return true
            }
        )

        XCTAssertEqual(
            emitter.emit(
                ActionPreset.codexDictate.action,
                behavior: .toggleHold,
                releaseFollowUp: .pressReturn,
                emissionGuard: { focusMatches }
            ),
            .held
        )
        focusMatches = false
        XCTAssertEqual(
            emitter.emit(ActionPreset.macOSDictation.action, behavior: .tap),
            .releasedWithoutFollowUp
        )
        XCTAssertNil(emitter.heldChord)
        XCTAssertEqual(events.map(\.0), [2, 2])
        XCTAssertEqual(events.map(\.1), [true, false])
    }

    func testFocusChangeDuringReleaseDelaySkipsReturn() {
        var releaseGuardChecks = 0
        var events: [(CGKeyCode, Bool)] = []
        let emitter = ShortcutEmitter(
            permissionCheck: { true },
            eventPoster: { code, _, isDown in
                events.append((code, isDown))
                return true
            }
        )

        XCTAssertEqual(
            emitter.emit(
                ActionPreset.codexDictate.action,
                behavior: .toggleHold,
                releaseFollowUp: .pressReturn,
                emissionGuard: {
                    releaseGuardChecks += 1
                    return releaseGuardChecks < 3
                }
            ),
            .held
        )
        XCTAssertEqual(
            emitter.emit(ActionPreset.codexDictate.action, behavior: .toggleHold),
            .releasedWithoutFollowUp
        )
        XCTAssertEqual(events.map(\.0), [2, 2])
        XCTAssertEqual(events.map(\.1), [true, false])
    }

    func testFailedKeyUpRetainsHeldShortcutForRetry() {
        let emitter = ShortcutEmitter(
            permissionCheck: { true },
            eventPoster: { _, _, isDown in isDown }
        )

        XCTAssertEqual(emitter.emit(ActionPreset.codexDictate.action, behavior: .toggleHold), .held)
        XCTAssertFalse(emitter.releaseHeld())
        XCTAssertNotNil(emitter.heldChord)
    }

    func testEmissionGuardPreventsShortcutPostingAfterFocusChanges() {
        var events: [(CGKeyCode, Bool)] = []
        let emitter = ShortcutEmitter(
            permissionCheck: { true },
            eventPoster: { code, _, isDown in
                events.append((code, isDown))
                return true
            }
        )

        XCTAssertEqual(
            emitter.emit(
                ActionPreset.hermesVoiceMode.action,
                behavior: .tap,
                emissionGuard: { false }
            ),
            .failed
        )
        XCTAssertTrue(events.isEmpty)
    }

    func testSavedOptionCodexShortcutMigratesToControl() throws {
        let suite = "MicTriggerMigrationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let oldAction = ShortcutAction.keyChord(KeyChord(
            keyCode: 2,
            modifiers: [.option, .shift],
            keyLabel: "D"
        ))
        let oldPreferences = AppPreferences(mappings: [
            TriggerMapping(
                pressCount: 1,
                title: "Codex Dictate",
                action: oldAction,
                behavior: .toggleHold,
                releaseFollowUp: .pressReturn
            ),
        ])
        oldPreferences.save(to: defaults)

        let migrated = AppPreferences.load(from: defaults)
        XCTAssertEqual(migrated.mappings[0].action, ActionPreset.codexDictate.action)
        XCTAssertEqual(migrated.mappings[0].action.display, "⌃⇧D")
        XCTAssertEqual(migrated.mappings[0].linkedShortcut, .codexHoldToDictate)
    }
}
