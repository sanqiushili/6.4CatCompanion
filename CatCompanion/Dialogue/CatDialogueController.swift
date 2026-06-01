import Foundation

@MainActor
final class CatDialogueController {
    var onListening: (() -> Void)?
    var onTalking: (() -> Void)?
    var onFinished: (() -> Void)?
    var onMouthIndex: ((Int) -> Void)?
    var onTurnStarted: (() -> Void)?

    private let recorder = DialogueAudioRecorder()
    private let player = DialogueAudioPlayer()
    private let mouthScheduler = MouthCueScheduler()
    private var task: Task<Void, Never>?

    init() {
        DoubaoVoiceConfiguration.writeTemplateIfNeeded()
        mouthScheduler.onMouthIndex = { [weak self] index in
            self?.onMouthIndex?(index)
        }
    }

    func startTurn() {
        guard task == nil else { return }

        task = Task { [weak self] in
            guard let self else { return }
            onTurnStarted?()
            defer {
                self.task = nil
                self.mouthScheduler.stop()
                self.onFinished?()
            }

            do {
                onListening?()
                let userAudio = try await recorder.record(maxSeconds: 5.0, silenceTimeout: 1.1)
                let config = try DoubaoVoiceConfiguration.load()
                let client = DoubaoRealtimeDialogueClient(config: config)
                let response = try await client.send(audioPCM: userAudio)

                NSLog("CatCompanion: user said: \(response.userText)")
                NSLog("CatCompanion: assistant replied: \(response.assistantText)")

                onTalking?()
                let duration = Double(response.audioPCM.count) / (response.sampleRate * 2.0)
                mouthScheduler.start(text: response.assistantText, duration: duration)
                await player.play(pcmS16LE: response.audioPCM, sampleRate: response.sampleRate)
            } catch {
                NSLog("CatCompanion: dialogue failed: \(error.localizedDescription)")
            }
        }
    }
}
