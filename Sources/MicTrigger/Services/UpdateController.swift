import Combine
import Foundation
import Sparkle

@MainActor
final class UpdateController: ObservableObject {
    @Published private(set) var canCheckForUpdates: Bool

    private let updaterController: SPUStandardUpdaterController?
    private let checkAction: () -> Void

    init() {
        guard Self.isConfigured(infoDictionary: Bundle.main.infoDictionary) else {
            updaterController = nil
            canCheckForUpdates = false
            checkAction = {}
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        updaterController = controller
        canCheckForUpdates = controller.updater.canCheckForUpdates
        checkAction = controller.updater.checkForUpdates
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheckForUpdates)
    }

    init(canCheckForUpdates: Bool, checkAction: @escaping () -> Void) {
        updaterController = nil
        self.canCheckForUpdates = canCheckForUpdates
        self.checkAction = checkAction
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        checkAction()
    }

    nonisolated static func isConfigured(infoDictionary: [String: Any]?) -> Bool {
        guard
            let feedURL = infoDictionary?["SUFeedURL"] as? String,
            let feedComponents = URLComponents(string: feedURL),
            feedComponents.scheme == "https",
            feedComponents.host != nil,
            let publicKey = infoDictionary?["SUPublicEDKey"] as? String,
            let publicKeyData = Data(base64Encoded: publicKey),
            publicKeyData.count == 32
        else {
            return false
        }
        return true
    }
}
