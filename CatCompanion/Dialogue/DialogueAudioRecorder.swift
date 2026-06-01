import AVFoundation
import Foundation

final class DialogueAudioRecorder {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var chunks: [Data] = []
    private var detectedSpeech = false
    private var lastSpeechDate: Date?

    private let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: true
    )!

    func record(maxSeconds: TimeInterval, silenceTimeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            var timer: Timer?
            var didFinish = false
            let startDate = Date()

            let finish: (String) -> Void = { [weak self] reason in
                guard !didFinish else { return }
                didFinish = true
                timer?.invalidate()
                guard let self else {
                    continuation.resume(returning: Data())
                    return
                }
                let audio = self.stop(reason: reason)
                continuation.resume(returning: audio)
            }

            do {
                try start()
            } catch {
                continuation.resume(throwing: error)
                return
            }

            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self else {
                    finish("recorder released")
                    return
                }

                let now = Date()
                let elapsed = now.timeIntervalSince(startDate)
                let state = self.currentSpeechState()
                if elapsed >= maxSeconds {
                    finish("max duration")
                    return
                }

                if
                    state.detectedSpeech,
                    let lastSpeechDate = state.lastSpeechDate,
                    elapsed >= 1.0,
                    now.timeIntervalSince(lastSpeechDate) >= silenceTimeout
                {
                    finish("silence")
                }
            }
        }
    }

    private func start() throws {
        lock.lock()
        chunks.removeAll()
        detectedSpeech = false
        lastSpeechDate = nil
        lock.unlock()

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: inputFormat, to: outputFormat)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.append(buffer: buffer)
        }

        engine.prepare()
        try engine.start()
        NSLog("CatCompanion: dialogue recorder started")
    }

    private func stop(reason: String) -> Data {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil

        lock.lock()
        let audio = chunks.reduce(into: Data()) { result, chunk in
            result.append(chunk)
        }
        lock.unlock()

        NSLog("CatCompanion: dialogue recorder stopped reason=\(reason) bytes=\(audio.count)")
        return audio
    }

    private func append(buffer: AVAudioPCMBuffer) {
        guard
            let converter,
            let convertedBuffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * outputFormat.sampleRate / buffer.format.sampleRate) + 1
            )
        else { return }

        var error: NSError?
        var didProvideBuffer = false
        let status = converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
            if didProvideBuffer {
                outStatus.pointee = .noDataNow
                return nil
            }
            didProvideBuffer = true
            outStatus.pointee = .haveData
            return buffer
        }

        guard status != .error, error == nil, let channelData = convertedBuffer.int16ChannelData else { return }

        let frameLength = Int(convertedBuffer.frameLength)
        let byteCount = frameLength * MemoryLayout<Int16>.size
        let audio = Data(bytes: channelData[0], count: byteCount)

        var absoluteTotal = 0
        for index in 0..<frameLength {
            absoluteTotal += abs(Int(channelData[0][index]))
        }
        let averageLevel = frameLength > 0 ? absoluteTotal / frameLength : 0

        lock.lock()
        chunks.append(audio)
        if averageLevel > 450 {
            detectedSpeech = true
            lastSpeechDate = Date()
        }
        lock.unlock()
    }

    private func currentSpeechState() -> (detectedSpeech: Bool, lastSpeechDate: Date?) {
        lock.lock()
        let state = (detectedSpeech, lastSpeechDate)
        lock.unlock()
        return state
    }
}
