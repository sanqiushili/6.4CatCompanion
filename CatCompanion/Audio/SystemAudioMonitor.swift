import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

final class SystemAudioMonitor: NSObject, SCStreamOutput, SCStreamDelegate {
    var onUpdate: ((AudioAnalysisSnapshot) -> Void)?

    private let sampleQueue = DispatchQueue(label: "CatCompanion.system-audio")
    private let detector = AudioLevelBeatDetector()
    private var stream: SCStream?

    func start() async throws {
        guard stream == nil else { return }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw AudioMonitorError.noDisplay
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 44_100
        configuration.channelCount = 2

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        self.stream = stream
        try await stream.startCapture()
        NSLog("CatCompanion: system audio monitor started")
    }

    func stop() async {
        guard let stream else { return }
        try? await stream.stopCapture()
        self.stream = nil
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("CatCompanion: ScreenCaptureKit stream stopped: \(error.localizedDescription)")
        self.stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, CMSampleBufferDataIsReady(sampleBuffer) else { return }

        let samples = extractFloatSamples(from: sampleBuffer)
        guard let snapshot = detector.ingest(samples: samples) else { return }
        onUpdate?(snapshot)
    }

    private func extractFloatSamples(from sampleBuffer: CMSampleBuffer) -> [Float] {
        guard
            let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
            let audioDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee
        else { return [] }

        guard audioDescription.mFormatID == kAudioFormatLinearPCM else { return [] }

        let flags = audioDescription.mFormatFlags
        let isFloat = flags & kAudioFormatFlagIsFloat != 0
        let isSignedInteger = flags & kAudioFormatFlagIsSignedInteger != 0
        let isBigEndian = flags & kAudioFormatFlagIsBigEndian != 0
        let bitsPerChannel = Int(audioDescription.mBitsPerChannel)
        let bytesPerSample = max(1, bitsPerChannel / 8)
        guard !isBigEndian else { return [] }

        var bufferListSize = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &bufferListSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: nil
        )
        guard sizeStatus == noErr, bufferListSize > 0 else { return [] }

        let rawBufferList = UnsafeMutableRawPointer.allocate(
            byteCount: bufferListSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawBufferList.deallocate() }

        let audioBufferList = rawBufferList.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: audioBufferList,
            bufferListSize: bufferListSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: &blockBuffer
        )

        guard status == noErr else { return [] }

        var samples: [Float] = []
        for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
            guard let data = buffer.mData else { continue }
            appendSamples(
                from: data,
                byteCount: Int(buffer.mDataByteSize),
                bytesPerSample: bytesPerSample,
                bitsPerChannel: bitsPerChannel,
                isFloat: isFloat,
                isSignedInteger: isSignedInteger,
                to: &samples
            )
        }
        return samples
    }

    private func appendSamples(
        from data: UnsafeMutableRawPointer,
        byteCount: Int,
        bytesPerSample: Int,
        bitsPerChannel: Int,
        isFloat: Bool,
        isSignedInteger: Bool,
        to samples: inout [Float]
    ) {
        let count = byteCount / bytesPerSample
        samples.reserveCapacity(samples.count + count)

        if isFloat, bitsPerChannel == 32 {
            let values = data.assumingMemoryBound(to: Float.self)
            for index in 0..<count {
                samples.append(values[index])
            }
        } else if isSignedInteger, bitsPerChannel == 16 {
            let values = data.assumingMemoryBound(to: Int16.self)
            for index in 0..<count {
                samples.append(Float(values[index]) / Float(Int16.max))
            }
        } else if isSignedInteger, bitsPerChannel == 32 {
            let values = data.assumingMemoryBound(to: Int32.self)
            for index in 0..<count {
                samples.append(Float(values[index]) / Float(Int32.max))
            }
        }
    }
}

enum AudioMonitorError: LocalizedError {
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .noDisplay:
            return "No display is available for ScreenCaptureKit audio capture."
        }
    }
}
