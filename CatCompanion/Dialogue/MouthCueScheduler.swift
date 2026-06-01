import Foundation

@MainActor
final class MouthCueScheduler {
    var onMouthIndex: ((Int) -> Void)?

    private var task: Task<Void, Never>?

    func start(text: String, duration: TimeInterval) {
        stop()

        let cues = Self.makeCues(from: text)
        guard !cues.isEmpty, duration > 0 else {
            onMouthIndex?(0)
            return
        }

        task = Task { [weak self] in
            guard let self else { return }

            let step = max(0.08, duration / Double(cues.count))
            for cue in cues {
                guard !Task.isCancelled else { return }
                onMouthIndex?(cue)
                try? await Task.sleep(for: .seconds(step))
            }

            onMouthIndex?(0)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        onMouthIndex?(0)
    }

    private static func makeCues(from text: String) -> [Int] {
        var result: [Int] = []
        for scalar in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar) {
                result.append(0)
                continue
            }

            let character = Character(scalar)
            result.append(mouthIndex(for: String(character)))
        }
        return result.isEmpty ? [0] : result
    }

    private static func mouthIndex(for character: String) -> Int {
        if "吗妈嘛麻马吧把爸八他她它大打拿哪那啊呀啦".contains(character) {
            return 2
        }
        if "诶欸呢没美每很真们门人恩分".contains(character) {
            return 3
        }
        if "哦喔我窝说中种重钟用有口后头".contains(character) {
            return 4
        }
        if "乌无五屋去鱼雨路录如入出书".contains(character) {
            return 5
        }
        if "一你尼气七是十喜西细里力".contains(character) {
            return 6
        }
        if "吗妈嘛麻马没美每门们吧把爸不怕跑朋碰".contains(character) {
            return 1
        }
        return 2
    }
}
