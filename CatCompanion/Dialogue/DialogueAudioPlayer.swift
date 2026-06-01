import AVFoundation
import Foundation

final class DialogueAudioPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var continuation: CheckedContinuation<Void, Never>?

    func play(pcmS16LE data: Data, sampleRate: Double) async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            do {
                let wav = Self.wavData(fromPCM: data, sampleRate: UInt32(sampleRate), channels: 1)
                let player = try AVAudioPlayer(data: wav)
                self.player = player
                player.delegate = self
                player.prepareToPlay()
                player.play()
            } catch {
                NSLog("CatCompanion: audio playback failed: \(error.localizedDescription)")
                continuation.resume()
            }
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        continuation?.resume()
        continuation = nil
        self.player = nil
    }

    private static func wavData(fromPCM pcm: Data, sampleRate: UInt32, channels: UInt16) -> Data {
        let bitsPerSample: UInt16 = 16
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        var data = Data()

        data.append("RIFF".data(using: .ascii)!)
        data.appendUInt32LE(UInt32(36 + pcm.count))
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.appendUInt32LE(16)
        data.appendUInt16LE(1)
        data.appendUInt16LE(channels)
        data.appendUInt32LE(sampleRate)
        data.appendUInt32LE(byteRate)
        data.appendUInt16LE(blockAlign)
        data.appendUInt16LE(bitsPerSample)
        data.append("data".data(using: .ascii)!)
        data.appendUInt32LE(UInt32(pcm.count))
        data.append(pcm)

        return data
    }
}

private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        var littleEndian = value.littleEndian
        append(Data(bytes: &littleEndian, count: MemoryLayout<UInt16>.size))
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        var littleEndian = value.littleEndian
        append(Data(bytes: &littleEndian, count: MemoryLayout<UInt32>.size))
    }
}
