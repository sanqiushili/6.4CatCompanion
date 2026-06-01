import AppKit

@MainActor
final class FloatingCatWindowController: NSWindowController {
    private enum DefaultsKey {
        static let windowFrame = "CatCompanion.windowFrame"
    }

    private let riveController = CatRiveController()
    private let modeController = CatModeController()
    private let audioMonitor = SystemAudioMonitor()
    private let wakeWordListener = WakeWordListener()
    private let dialogueController = CatDialogueController()
    private var settingsWindowController: SettingsWindowController?

    init() {
        let frame = Self.startFrame()
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = false

        super.init(window: window)

        let contentView = DraggableContentView(frame: NSRect(origin: .zero, size: frame.size))
        contentView.autoresizingMask = [.width, .height]

        let riveView = riveController.makeView()
        riveView.frame = contentView.bounds
        riveView.autoresizingMask = [.width, .height]
        contentView.addSubview(riveView)

        contentView.onClick = { [weak self] in
            self?.startDialogueTurn()
        }
        contentView.onDragEnded = { [weak self] in
            self?.persistWindowPosition()
        }

        window.contentView = contentView

        modeController.onChange = { [weak self] status, speed in
            self?.riveController.apply(status: status, speed: speed)
        }

        audioMonitor.onUpdate = { [weak self] snapshot in
            Task { @MainActor in
                self?.modeController.updateAudio(isPlaying: snapshot.isPlaying, bpm: snapshot.bpm)
            }
        }

        wakeWordListener.onWake = { [weak self] in
            Task { @MainActor in
                self?.startDialogueTurn()
            }
        }

        dialogueController.onListening = { [weak self] in
            self?.modeController.enterListen()
        }
        dialogueController.onTurnStarted = { [weak self] in
            self?.wakeWordListener.stop()
        }
        dialogueController.onTalking = { [weak self] in
            self?.modeController.enterTalking()
        }
        dialogueController.onFinished = { [weak self] in
            self?.riveController.applyMouthIndex(0)
            self?.modeController.leaveTalking()
            self?.wakeWordListener.start()
        }
        dialogueController.onMouthIndex = { [weak self] mouthIndex in
            self?.riveController.applyMouthIndex(mouthIndex)
        }

        modeController.start()
        startAudioMonitor()
        wakeWordListener.start()
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        guard let window else { return }

        window.center()
        window.setFrame(Self.clampedToVisibleScreen(window.frame), display: true)
        window.makeKeyAndOrderFront(sender)
        window.orderFrontRegardless()
        NSApp.activate()
        NSLog("CatCompanion: ordered window frame=\(NSStringFromRect(window.frame)) visible=\(window.isVisible)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func persistWindowPosition() {
        guard let frame = window?.frame else { return }
        UserDefaults.standard.set(NSStringFromRect(frame), forKey: DefaultsKey.windowFrame)
    }

    private func startAudioMonitor() {
        Task {
            do {
                try await audioMonitor.start()
            } catch {
                NSLog("CatCompanion: system audio monitor failed: \(error.localizedDescription)")
            }
        }
    }

    private func startDialogueTurn() {
        guard DoubaoVoiceConfiguration.loadOrDefault().isReady else {
            if settingsWindowController == nil {
                settingsWindowController = SettingsWindowController()
            }
            settingsWindowController?.showWindow(nil)
            NSLog("CatCompanion: Doubao config is incomplete")
            return
        }

        dialogueController.startTurn()
    }

    private static func startFrame() -> NSRect {
        clampedToVisibleScreen(defaultFrame())
    }

    private static func savedFrame() -> NSRect? {
        guard
            let value = UserDefaults.standard.string(forKey: DefaultsKey.windowFrame),
            !value.isEmpty
        else { return nil }

        let frame = NSRectFromString(value)
        return frame.width > 40 && frame.height > 40 ? frame : nil
    }

    private static func clampedToVisibleScreen(_ frame: NSRect) -> NSRect {
        let visibleFrame = NSScreen.screens
            .map(\.visibleFrame)
            .first { $0.intersects(frame) } ?? NSScreen.main?.visibleFrame ?? defaultVisibleFrame

        let width = min(max(frame.width, 120), visibleFrame.width)
        let height = min(max(frame.height, 120), visibleFrame.height)
        let x = min(max(frame.minX, visibleFrame.minX), visibleFrame.maxX - width)
        let y = min(max(frame.minY, visibleFrame.minY), visibleFrame.maxY - height)

        return NSRect(x: x, y: y, width: width, height: height)
    }

    private static func defaultFrame() -> NSRect {
        let size = NSSize(width: 240, height: 240)
        let visibleFrame = NSScreen.main?.visibleFrame ?? defaultVisibleFrame
        return NSRect(
            x: visibleFrame.maxX - size.width - 48,
            y: visibleFrame.minY + 80,
            width: size.width,
            height: size.height
        )
    }

    private static let defaultVisibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
}
