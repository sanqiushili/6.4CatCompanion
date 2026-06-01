import AVFoundation
import Foundation
import Speech

final class WakeWordListener {
    var onWake: (() -> Void)?

    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var isRunning = false
    private var shouldRun = false
    private var lastWakeTime: Date?

    func start() {
        shouldRun = true
        guard !isRunning else { return }

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            guard status == .authorized else {
                NSLog("CatCompanion: speech recognition permission status=\(status.rawValue)")
                return
            }

            DispatchQueue.main.async {
                self?.startAudioRecognition()
            }
        }
    }

    func stop() {
        shouldRun = false
        stopAudioRecognition()
    }

    private func stopAudioRecognition() {
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isRunning = false
    }

    private func startAudioRecognition() {
        guard shouldRun else { return }
        guard !isRunning else { return }
        guard let recognizer, recognizer.isAvailable else {
            NSLog("CatCompanion: zh-CN speech recognizer is unavailable")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.contextualStrings = ["小猫听令", "小猫听命", "小猫", "听令"]
        request.taskHint = .search
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
            request?.append(buffer)
        }

        audioEngine.prepare()

        do {
            try audioEngine.start()
            isRunning = true
            NSLog("CatCompanion: wake word listener started")
        } catch {
            NSLog("CatCompanion: microphone capture failed: \(error.localizedDescription)")
            stop()
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            if let transcript = result?.bestTranscription.formattedString {
                self.handle(transcript: transcript)
            }

            if error != nil || result?.isFinal == true {
                self.restartSoon()
            }
        }
    }

    private func handle(transcript: String) {
        let normalized = transcript
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: "。", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: ".", with: "")

        guard Self.matchesWakeWord(normalized) else { return }

        if let lastWakeTime, Date().timeIntervalSince(lastWakeTime) < 1.5 {
            return
        }

        lastWakeTime = Date()
        NSLog("CatCompanion: wake word recognized")
        onWake?()
    }

    private static func matchesWakeWord(_ text: String) -> Bool {
        let exactMatches = [
            "小猫听令",
            "小猫听命",
            "小猫听着",
            "小猫听见",
            "小猫听",
            "小猫停令",
            "小猫厅令",
            "小猫精灵",
            "小猫挺灵"
        ]

        if exactMatches.contains(where: { text.contains($0) }) {
            return true
        }

        guard text.contains("小猫") else { return false }
        return text.contains("听") || text.contains("令") || text.contains("命") || text.contains("灵")
    }

    private func restartSoon() {
        stopAudioRecognition()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard self?.shouldRun == true else { return }
            self?.start()
        }
    }
}
