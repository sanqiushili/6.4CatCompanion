import Foundation

struct DoubaoVoiceConfiguration: Codable {
    var apiKey: String
    var endpoint: String
    var resourceID: String
    var speaker: String
    var botName: String
    var systemRole: String

    private enum CodingKeys: String, CodingKey {
        case apiKey = "api_key"
        case endpoint
        case resourceID = "resource_id"
        case speaker
        case botName = "bot_name"
        case systemRole = "system_role"
    }

    init(
        apiKey: String,
        endpoint: String,
        resourceID: String,
        speaker: String,
        botName: String,
        systemRole: String
    ) {
        self.apiKey = apiKey
        self.endpoint = endpoint
        self.resourceID = resourceID
        self.speaker = speaker
        self.botName = botName
        self.systemRole = systemRole
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        apiKey = try container.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        endpoint = try container.decodeIfPresent(String.self, forKey: .endpoint) ?? ""
        resourceID = try container.decodeIfPresent(String.self, forKey: .resourceID) ?? ""
        speaker = try container.decodeIfPresent(String.self, forKey: .speaker) ?? ""
        botName = try container.decodeIfPresent(String.self, forKey: .botName) ?? ""
        systemRole = try container.decodeIfPresent(String.self, forKey: .systemRole) ?? ""
    }

    static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cat-companion", isDirectory: true)
            .appendingPathComponent("doubao.json")
    }

    static func load() throws -> DoubaoVoiceConfiguration {
        let data = try Data(contentsOf: configURL)
        var config = try JSONDecoder().decode(DoubaoVoiceConfiguration.self, from: data)
        config.applyDefaults()
        return config
    }

    static func loadOrDefault() -> DoubaoVoiceConfiguration {
        (try? load()) ?? .default
    }

    static func save(_ config: DoubaoVoiceConfiguration) throws {
        let url = configURL
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: url, options: .atomic)
    }

    var isReady: Bool {
        let value = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && !value.contains("你的")
    }

    static let `default` = DoubaoVoiceConfiguration(
        apiKey: "",
        endpoint: "wss://openspeech.bytedance.com/api/v3/realtime/dialogue",
        resourceID: "volc.speech.dialog",
        speaker: "zh_female_vv_jupiter_bigtts",
        botName: "小猫",
        systemRole: "你是一只可爱、简短、有陪伴感的小猫。回答尽量自然，控制在一句到两句话。"
    )

    static func writeTemplateIfNeeded() {
        let url = configURL
        guard !FileManager.default.fileExists(atPath: url.path) else { return }

        do {
            try save(.default)
        } catch {
            NSLog("CatCompanion: failed to write doubao config template: \(error.localizedDescription)")
        }
    }

    private mutating func applyDefaults() {
        self = DoubaoVoiceConfiguration(
            apiKey: apiKey,
            endpoint: endpoint.isEmpty ? "wss://openspeech.bytedance.com/api/v3/realtime/dialogue" : endpoint,
            resourceID: resourceID.isEmpty ? "volc.speech.dialog" : resourceID,
            speaker: speaker.isEmpty ? "zh_female_vv_jupiter_bigtts" : speaker,
            botName: botName.isEmpty ? "小猫" : botName,
            systemRole: systemRole.isEmpty ? "你是一只可爱、简短、有陪伴感的小猫。" : systemRole
        )
    }
}
