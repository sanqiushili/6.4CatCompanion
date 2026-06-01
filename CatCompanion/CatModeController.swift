import Foundation

@MainActor
final class CatModeController {
    var onChange: ((CatStatus, Float) -> Void)?

    private(set) var status: CatStatus = .default
    private(set) var speed: Float = 1.0

    private var audioIsPlaying = false
    private var latestMusicSpeed: Float = 1.0
    private let musicSpeedRiseSmoothing: Float = 0.55
    private let musicSpeedFallSmoothing: Float = 0.16
    private var listenExitTask: Task<Void, Never>?
    private var listenEnteredAt: Date?

    func start() {
        publish(status: .default, speed: 1.0)
    }

    func updateAudio(isPlaying: Bool, bpm: Float?) {
        audioIsPlaying = isPlaying
        if isPlaying, let bpm {
            let targetSpeed = bpm / 60.0
            let smoothing = targetSpeed > latestMusicSpeed ? musicSpeedRiseSmoothing : musicSpeedFallSmoothing
            latestMusicSpeed = latestMusicSpeed * (1.0 - smoothing) + targetSpeed * smoothing
        } else if !isPlaying {
            latestMusicSpeed = 1.0
        }

        guard status != .listen, status != .talking else {
            return
        }

        if isPlaying {
            publish(status: .music, speed: latestMusicSpeed)
        } else {
            publish(status: .default, speed: 1.0)
        }
    }

    func enterListen() {
        listenEnteredAt = Date()
        publish(status: .listen, speed: 1.0)
        resetListenTimeout()
    }

    func enterTalking() {
        listenExitTask?.cancel()
        listenEnteredAt = nil
        publish(status: .talking, speed: 1.0)
    }

    func leaveTalking() {
        if audioIsPlaying {
            publish(status: .music, speed: latestMusicSpeed)
        } else {
            publish(status: .default, speed: 1.0)
        }
    }

    private func resetListenTimeout() {
        guard status == .listen else { return }

        listenExitTask?.cancel()
        listenExitTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.leaveListenAfterSilence()
        }
    }

    private func leaveListenAfterSilence() {
        listenEnteredAt = nil
        if audioIsPlaying {
            publish(status: .music, speed: latestMusicSpeed)
        } else {
            publish(status: .default, speed: 1.0)
        }
    }

    private func publish(status: CatStatus, speed: Float) {
        guard self.status != status || abs(self.speed - speed) > 0.02 else { return }
        self.status = status
        self.speed = speed
        NSLog("CatCompanion: mode=\(status.rawValue) speed=\(String(format: "%.2f", speed))")
        onChange?(status, speed)
    }
}
