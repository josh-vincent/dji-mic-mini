import Foundation

enum ButtonPhase: Equatable {
    case down
    case up
}

final class PressSequenceRecognizer {
    private let interval: TimeInterval
    private let maximumTapDuration: TimeInterval
    private let queue: DispatchQueue
    private var pendingCount = 0
    private var pendingWorkItem: DispatchWorkItem?
    private var holdWorkItem: DispatchWorkItem?
    private var buttonDownAt: TimeInterval?
    private var didExpireCurrentHold = false
    var onSequenceStarted: (() -> Void)?
    var onSequence: ((Int) -> Void)?
    var onCancelled: (() -> Void)?

    init(
        interval: TimeInterval = 0.42,
        maximumTapDuration: TimeInterval = 0.8,
        queue: DispatchQueue = .main
    ) {
        self.interval = interval
        self.maximumTapDuration = maximumTapDuration
        self.queue = queue
    }

    func register(
        _ phase: ButtonPhase,
        at timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        switch phase {
        case .down:
            registerDown(at: timestamp)
        case .up:
            registerUp(at: timestamp)
        }
    }

    private func registerDown(at timestamp: TimeInterval) {
        guard buttonDownAt == nil else { return }
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        buttonDownAt = timestamp
        didExpireCurrentHold = false
        if pendingCount == 0 {
            onSequenceStarted?()
        }

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.buttonDownAt == timestamp else { return }
            self.didExpireCurrentHold = true
            self.cancelPendingSequence()
        }
        holdWorkItem = item
        queue.asyncAfter(deadline: .now() + maximumTapDuration, execute: item)
    }

    private func registerUp(at timestamp: TimeInterval) {
        guard let downAt = buttonDownAt else { return }
        buttonDownAt = nil
        holdWorkItem?.cancel()
        holdWorkItem = nil

        guard !didExpireCurrentHold else {
            didExpireCurrentHold = false
            return
        }

        guard timestamp >= downAt, timestamp - downAt <= maximumTapDuration else {
            cancelPendingSequence()
            return
        }

        pendingCount += 1

        if pendingCount >= 3 {
            finish()
            return
        }

        let item = DispatchWorkItem { [weak self] in
            self?.finish()
        }
        pendingWorkItem = item
        queue.asyncAfter(deadline: .now() + interval, execute: item)
    }

    func flush() {
        guard buttonDownAt == nil else { return }
        pendingWorkItem?.cancel()
        finish()
    }

    private func cancelPendingSequence() {
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
        holdWorkItem?.cancel()
        holdWorkItem = nil
        pendingCount = 0
        onCancelled?()
    }

    private func finish() {
        guard pendingCount > 0 else { return }
        let count = pendingCount
        pendingCount = 0
        pendingWorkItem = nil
        onSequence?(count)
    }
}
