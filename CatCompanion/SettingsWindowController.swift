import AppKit

@MainActor
final class SettingsWindowController: NSWindowController {
    private let apiKeyField = NSSecureTextField()
    private let endpointField = NSTextField()
    private let resourceIDField = NSTextField()
    private let speakerField = NSTextField()
    private let botNameField = NSTextField()
    private let systemRoleField = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "")

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "小猫语音设置"
        window.isReleasedWhenClosed = false

        super.init(window: window)
        buildUI()
        loadValues()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func showWindow(_ sender: Any?) {
        loadValues()
        super.showWindow(sender)
        window?.center()
        window?.makeKeyAndOrderFront(sender)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let scrollView = NSScrollView()
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.documentView = systemRoleField
        systemRoleField.minSize = NSSize(width: 0, height: 96)
        systemRoleField.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        systemRoleField.isVerticallyResizable = true
        systemRoleField.isHorizontallyResizable = false
        systemRoleField.textContainer?.containerSize = NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude)
        systemRoleField.textContainer?.widthTracksTextView = true
        systemRoleField.font = .systemFont(ofSize: 13)

        let form = NSGridView(views: [
            row("API Key", apiKeyField),
            row("Endpoint", endpointField),
            row("Resource ID", resourceIDField),
            row("Speaker", speakerField),
            row("Bot Name", botNameField),
            row("System Role", scrollView)
        ])
        form.translatesAutoresizingMaskIntoConstraints = false
        form.rowSpacing = 10
        form.columnSpacing = 12
        form.column(at: 0).xPlacement = .trailing
        form.column(at: 1).width = 440

        for field in [apiKeyField, endpointField, resourceIDField, speakerField, botNameField] {
            field.translatesAutoresizingMaskIntoConstraints = false
            field.controlSize = .regular
        }

        let saveButton = NSButton(title: "保存", target: self, action: #selector(saveTapped))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"

        let revealButton = NSButton(title: "在 Finder 中显示配置", target: self, action: #selector(revealConfigTapped))
        revealButton.bezelStyle = .rounded

        let buttons = NSStackView(views: [revealButton, saveButton])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(form)
        contentView.addSubview(statusLabel)
        contentView.addSubview(buttons)

        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 24),
            form.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            form.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            scrollView.heightAnchor.constraint(equalToConstant: 120),

            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            statusLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -24),

            buttons.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            buttons.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor)
        ])
    }

    private func row(_ label: String, _ view: NSView) -> [NSView] {
        let labelView = NSTextField(labelWithString: label)
        labelView.alignment = .right
        return [labelView, view]
    }

    private func loadValues() {
        let config = DoubaoVoiceConfiguration.loadOrDefault()
        apiKeyField.stringValue = config.apiKey
        endpointField.stringValue = config.endpoint
        resourceIDField.stringValue = config.resourceID
        speakerField.stringValue = config.speaker
        botNameField.stringValue = config.botName
        systemRoleField.string = config.systemRole
        statusLabel.stringValue = "配置保存到 \(DoubaoVoiceConfiguration.configURL.path)"
    }

    @objc private func saveTapped() {
        let config = DoubaoVoiceConfiguration(
            apiKey: apiKeyField.stringValue,
            endpoint: endpointField.stringValue,
            resourceID: resourceIDField.stringValue,
            speaker: speakerField.stringValue,
            botName: botNameField.stringValue,
            systemRole: systemRoleField.string
        )

        do {
            try DoubaoVoiceConfiguration.save(config)
            statusLabel.stringValue = config.isReady ? "已保存，可以使用语音对话。" : "已保存，但 API Key 还没填。"
        } catch {
            statusLabel.stringValue = "保存失败：\(error.localizedDescription)"
        }
    }

    @objc private func revealConfigTapped() {
        NSWorkspace.shared.activateFileViewerSelecting([DoubaoVoiceConfiguration.configURL])
    }
}
