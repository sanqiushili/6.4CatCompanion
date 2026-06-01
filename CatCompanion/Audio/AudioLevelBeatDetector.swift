import Foundation

struct AudioAnalysisSnapshot {
    let isPlaying: Bool
    let bpm: Float?
}

final class AudioLevelBeatDetector {
    private var energyHistory: [Float] = []
    private var beatTimes: [TimeInterval] = []
    private var bpmHistory: [Float] = []
    private var stableBPM: Float?
    private var lowPassState: Float = 0
    private var lastBeatTime: TimeInterval = 0
    private var lastAudibleTime: TimeInterval = 0
    private var lastPublishTime: TimeInterval = 0

    private let historyLimit = 96
    private let audibleThreshold: Float = 0.008
    private let beatEnergyFloor: Float = 0.0015
    private let minimumBeatGap: TimeInterval = 0.22
    private let lowPassAlpha: Float = 0.025

    func ingest(samples: [Float], timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> AudioAnalysisSnapshot? {
        guard !samples.isEmpty else { return nil }

        let audibleRMS = rootMeanSquare(samples)
        let beatRMS = lowFrequencyRootMeanSquare(samples)
        if audibleRMS > audibleThreshold {
            lastAudibleTime = timestamp
        }

        energyHistory.append(beatRMS)
        if energyHistory.count > historyLimit {
            energyHistory.removeFirst(energyHistory.count - historyLimit)
        }

        detectBeat(rms: beatRMS, timestamp: timestamp)

        if let bpm = estimatedBPM() {
            updateStableBPM(with: bpm)
        }

        guard timestamp - lastPublishTime > 0.5 else { return nil }
        lastPublishTime = timestamp

        let isPlaying = timestamp - lastAudibleTime < 1.2
        if !isPlaying {
            stableBPM = nil
            bpmHistory.removeAll()
            beatTimes.removeAll()
            lowPassState = 0
        }

        return AudioAnalysisSnapshot(
            isPlaying: isPlaying,
            bpm: stableBPM
        )
    }

    private func detectBeat(rms: Float, timestamp: TimeInterval) {
        guard energyHistory.count >= 24 else { return }

        let average = energyHistory.reduce(0, +) / Float(energyHistory.count)
        let peakThreshold = max(beatEnergyFloor, average * 1.55)
        guard rms > peakThreshold, timestamp - lastBeatTime > minimumBeatGap else { return }

        lastBeatTime = timestamp
        beatTimes.append(timestamp)
        if beatTimes.count > 24 {
            beatTimes.removeFirst(beatTimes.count - 24)
        }
    }

    private func estimatedBPM() -> Float? {
        guard beatTimes.count >= 6 else { return nil }

        let intervals = zip(beatTimes.dropFirst(), beatTimes).map(-)
        let usableIntervals = intervals.filter { $0 >= 0.22 && $0 <= 1.4 }.sorted()
        guard usableIntervals.count >= 4 else { return nil }

        let medianInterval = usableIntervals[usableIntervals.count / 2]
        let consistentIntervals = usableIntervals.filter { abs($0 - medianInterval) < medianInterval * 0.24 }
        guard consistentIntervals.count >= max(3, usableIntervals.count / 2) else { return nil }

        let bpm = Float(60.0 / medianInterval)

        if bpm > 240 {
            return bpm / 2
        } else {
            return bpm
        }
    }

    private func updateStableBPM(with bpm: Float) {
        let clamped = max(45, min(bpm, 240))
        bpmHistory.append(clamped)
        if bpmHistory.count > 8 {
            bpmHistory.removeFirst(bpmHistory.count - 8)
        }

        guard bpmHistory.count >= 3 else { return }

        let medianBPM = median(bpmHistory)
        if let stableBPM {
            let isSpeedingUp = medianBPM > stableBPM
            let recentBPMs = bpmHistory.suffix(3)
            let isConsistentlySlower = recentBPMs.count == 3 && recentBPMs.allSatisfy { $0 < stableBPM * 0.82 }
            if isConsistentlySlower {
                self.stableBPM = medianBPM
                return
            }

            let maxJump = isSpeedingUp ? max(24, stableBPM * 0.30) : max(10, stableBPM * 0.12)
            guard abs(medianBPM - stableBPM) <= maxJump else {
                return
            }
            let smoothing: Float = isSpeedingUp ? 0.42 : 0.18
            self.stableBPM = stableBPM * (1.0 - smoothing) + medianBPM * smoothing
        } else {
            self.stableBPM = medianBPM
        }
    }

    private func rootMeanSquare(_ samples: [Float]) -> Float {
        let sum = samples.reduce(Float.zero) { partial, sample in
            partial + sample * sample
        }
        return sqrt(sum / Float(samples.count))
    }

    private func lowFrequencyRootMeanSquare(_ samples: [Float]) -> Float {
        let sum = samples.reduce(Float.zero) { partial, sample in
            lowPassState += lowPassAlpha * (sample - lowPassState)
            return partial + lowPassState * lowPassState
        }
        return sqrt(sum / Float(samples.count))
    }

    private func median(_ values: [Float]) -> Float {
        let sortedValues = values.sorted()
        return sortedValues[sortedValues.count / 2]
    }
}
