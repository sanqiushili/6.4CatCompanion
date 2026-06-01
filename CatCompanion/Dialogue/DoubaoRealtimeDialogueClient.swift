import AVFoundation
import Foundation

struct DoubaoDialogueResponse {
    let userText: String
    let assistantText: String
    let audioPCM: Data
    let sampleRate: Double
}

final class DoubaoRealtimeDialogueClient: NSObject {
    private enum EventSend: UInt32 {
        case startConnection = 1
        case finishConnection = 2
        case startSession = 100
        case finishSession = 102
        case taskRequest = 200
        case chatTextQuery = 501
    }

    private enum EventReceive: UInt32 {
        case connectionStarted = 50
        case connectionFailed = 51
        case sessionStarted = 150
        case sessionFinished = 152
        case sessionFailed = 153
        case usage = 154
        case ttsSentenceStart = 350
        case ttsSentenceEnd = 351
        case ttsResponse = 352
        case ttsSubtitle = 364
        case ttsEnded = 359
        case asrInfo = 450
        case asrResponse = 451
        case asrEnded = 459
        case chatResponse = 550
        case chatTextQueryConfirmed = 553
        case chatEnded = 559
        case dialogCommonError = 599
    }

    private let config: DoubaoVoiceConfiguration
    private var urlSession: URLSession?
    private var webSocket: URLSessionWebSocketTask?
    private var responseContinuation: CheckedContinuation<DoubaoDialogueResponse, Error>?
    private var connectionContinuation: CheckedContinuation<Void, Error>?
    private var sessionContinuation: CheckedContinuation<Void, Error>?
    private var responseTimeoutTask: Task<Void, Never>?
    private var textQueryFallbackTask: Task<Void, Never>?
    private var sessionID = UUID().uuidString
    private var receivedAudio = Data()
    private var userText = ""
    private var assistantText = ""
    private var connectionStarted = false
    private var sessionStarted = false
    private var didSendFinishSession = false
    private var didReceiveTTSEnded = false
    private var didReceiveChatResponse = false
    private var didReceiveTTSResponse = false
    private var didSendTextQuery = false
    private var pendingError: Error?

    init(config: DoubaoVoiceConfiguration) {
        self.config = config
        super.init()
    }

    func send(audioPCM: Data) async throws -> DoubaoDialogueResponse {
        guard let url = URL(string: config.endpoint) else {
            throw DoubaoDialogueError.invalidEndpoint
        }

        sessionID = UUID().uuidString
        receivedAudio.removeAll()
        userText = ""
        assistantText = ""
        connectionStarted = false
        sessionStarted = false
        didSendFinishSession = false
        didReceiveTTSEnded = false
        didReceiveChatResponse = false
        didReceiveTTSResponse = false
        didSendTextQuery = false
        responseTimeoutTask?.cancel()
        responseTimeoutTask = nil
        textQueryFallbackTask?.cancel()
        textQueryFallbackTask = nil
        pendingError = nil

        var request = URLRequest(url: url)
        request.addValue(config.resourceID, forHTTPHeaderField: "X-Api-Resource-Id")
        request.addValue(config.apiKey, forHTTPHeaderField: "X-Api-Key")
        request.addValue(UUID().uuidString, forHTTPHeaderField: "X-Api-Connect-Id")

        NSLog(
            "CatCompanion: Doubao connecting host=%@ resourceID=%@ apiKeyLength=%d",
            url.host ?? "",
            config.resourceID,
            config.apiKey.count
        )

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        urlSession = session
        let task = session.webSocketTask(with: request)
        webSocket = task
        task.resume()
        receiveLoop()

        return try await withCheckedThrowingContinuation { continuation in
            self.responseContinuation = continuation
            Task {
                do {
                    try await self.sendPayload(self.startConnectionPayload())
                    try await self.waitForConnectionStarted()
                    try await self.sendPayload(self.startSessionPayload())
                    try await self.waitForSessionStarted()
                    try await self.sendAudio(audioPCM)
                    self.scheduleTextQueryFallback()
                    self.scheduleResponseTimeout()
                } catch {
                    self.finishWithError(error)
                }
            }
        }
    }

    private func receiveLoop() {
        webSocket?.receive { [weak self] result in
            guard let self else { return }

            switch result {
            case .failure(let error):
                self.finishWithError(error)
            case .success(let message):
                switch message {
                case .data(let data):
                    self.handle(data: data)
                case .string(let text):
                    NSLog("CatCompanion: Doubao text message \(text)")
                @unknown default:
                    break
                }
                self.receiveLoop()
            }
        }
    }

    private func handle(data: Data) {
        do {
            let response = try parseResponse(data)
            if let message = serverMessage(from: response) {
                finishWithError(DoubaoDialogueError.server(message))
                return
            }

            switch response.event {
            case EventReceive.connectionStarted.rawValue:
                NSLog("CatCompanion: Doubao event ConnectionStarted")
                connectionStarted = true
                connectionContinuation?.resume()
                connectionContinuation = nil
            case EventReceive.connectionFailed.rawValue:
                finishWithError(DoubaoDialogueError.server("Doubao connection failed."))
            case EventReceive.sessionStarted.rawValue:
                NSLog("CatCompanion: Doubao event SessionStarted")
                sessionStarted = true
                sessionContinuation?.resume()
                sessionContinuation = nil
            case EventReceive.asrResponse.rawValue:
                if let text = recognizedText(from: response.json), !text.isEmpty {
                    userText = text
                    NSLog("CatCompanion: Doubao ASR textLength=%d", text.count)
                }
            case EventReceive.chatResponse.rawValue:
                didReceiveChatResponse = true
                if let content = response.json?["content"] as? String {
                    assistantText += content
                }
            case EventReceive.ttsResponse.rawValue:
                didReceiveTTSResponse = true
                receivedAudio.append(response.payload)
            case EventReceive.ttsEnded.rawValue:
                didReceiveTTSEnded = true
                if !receivedAudio.isEmpty {
                    finishSuccessfully()
                }
            case EventReceive.chatEnded.rawValue:
                if didReceiveTTSEnded, !receivedAudio.isEmpty {
                    finishSuccessfully()
                }
            case EventReceive.asrInfo.rawValue,
                EventReceive.chatTextQueryConfirmed.rawValue,
                EventReceive.usage.rawValue,
                EventReceive.ttsSentenceStart.rawValue,
                EventReceive.ttsSentenceEnd.rawValue,
                EventReceive.ttsSubtitle.rawValue:
                break
            case EventReceive.asrEnded.rawValue:
                sendTextQueryFallbackIfNeeded()
            case EventReceive.sessionFinished.rawValue:
                guard responseContinuation != nil else { break }
                if !receivedAudio.isEmpty {
                    finishSuccessfully()
                } else {
                    finishWithError(DoubaoDialogueError.server("Doubao session finished before TTS response."))
                }
            case EventReceive.sessionFailed.rawValue, EventReceive.dialogCommonError.rawValue:
                finishWithError(DoubaoDialogueError.server("Doubao session failed."))
            default:
                NSLog(
                    "CatCompanion: Doubao unhandled event=%d payloadBytes=%d json=%@",
                    response.event,
                    response.payload.count,
                    response.json.map { "\($0)" } ?? "nil"
                )
                break
            }
        } catch {
            finishWithError(error)
        }
    }

    private func finishSuccessfully() {
        guard let continuation = responseContinuation else { return }
        self.responseContinuation = nil
        responseTimeoutTask?.cancel()
        responseTimeoutTask = nil
        textQueryFallbackTask?.cancel()
        textQueryFallbackTask = nil
        Task {
            try? await sendFinishSessionIfNeeded()
            try? await sendPayload(finishConnectionPayload())
            webSocket?.cancel(with: .normalClosure, reason: nil)
            urlSession?.invalidateAndCancel()
        }
        continuation.resume(returning: DoubaoDialogueResponse(
            userText: userText,
            assistantText: assistantText,
            audioPCM: receivedAudio,
            sampleRate: 24_000
        ))
    }

    private func finishWithError(_ error: Error) {
        pendingError = error
        responseTimeoutTask?.cancel()
        responseTimeoutTask = nil
        textQueryFallbackTask?.cancel()
        textQueryFallbackTask = nil
        connectionContinuation?.resume(throwing: error)
        connectionContinuation = nil
        sessionContinuation?.resume(throwing: error)
        sessionContinuation = nil

        guard let continuation = responseContinuation else {
            webSocket?.cancel(with: .goingAway, reason: nil)
            urlSession?.invalidateAndCancel()
            return
        }
        self.responseContinuation = nil
        webSocket?.cancel(with: .goingAway, reason: nil)
        urlSession?.invalidateAndCancel()
        continuation.resume(throwing: error)
    }

    private func waitForConnectionStarted() async throws {
        if connectionStarted { return }
        if let pendingError { throw pendingError }
        try await waitForStage("connection") { continuation in
            self.connectionContinuation = continuation
        }
        connectionContinuation = nil
    }

    private func waitForSessionStarted() async throws {
        if sessionStarted { return }
        if let pendingError { throw pendingError }
        try await waitForStage("session") { continuation in
            self.sessionContinuation = continuation
        }
        sessionContinuation = nil
    }

    private func waitForStage(
        _ stage: String,
        assign: @escaping (CheckedContinuation<Void, Error>) -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    assign(continuation)
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 8_000_000_000)
                throw DoubaoDialogueError.timeout(stage)
            }

            defer { group.cancelAll() }
            try await group.next()
        }
    }

    private func serverMessage(from response: ParsedDoubaoResponse) -> String? {
        guard let rawMessage = response.json?["message"] as? String ?? response.json?["error"] as? String else {
            return nil
        }

        if rawMessage.contains("invalid X-Api-Key") || rawMessage.contains("api key") {
            return "Doubao API Key is invalid. Please update API Key in settings."
        }

        return rawMessage
    }

    private func logHandshakeFailure(_ error: Error?) {
        let nsError = error as NSError?
        NSLog(
            "CatCompanion: Doubao websocket closed opened=%@ errorDomain=%@ errorCode=%d message=%@",
            connectionStarted ? "true" : "false",
            nsError?.domain ?? "",
            nsError?.code ?? 0,
            error?.localizedDescription ?? "none"
        )
    }

    private func sendAudio(_ audio: Data) async throws {
        let chunkSize = 2560
        var offset = 0
        while offset < audio.count {
            let end = min(offset + chunkSize, audio.count)
            try await sendPayload(taskRequestPayload(audio.subdata(in: offset..<end)))
            offset = end
            try await Task.sleep(nanoseconds: 80_000_000)
        }
    }

    private func sendFinishSessionIfNeeded() async throws {
        guard !didSendFinishSession else { return }
        didSendFinishSession = true
        try await sendPayload(finishSessionPayload())
    }

    private func scheduleTextQueryFallback() {
        textQueryFallbackTask?.cancel()
        textQueryFallbackTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
            } catch {
                return
            }
            self?.sendTextQueryFallbackIfNeeded()
        }
    }

    private func sendTextQueryFallbackIfNeeded() {
        guard !didSendTextQuery, !didReceiveChatResponse, !didReceiveTTSResponse, responseContinuation != nil else { return }
        let text = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            finishWithError(DoubaoDialogueError.server("No speech text was recognized."))
            return
        }

        didSendTextQuery = true
        Task {
            do {
                try await self.sendPayload(self.chatTextQueryPayload(text))
            } catch {
                self.finishWithError(error)
            }
        }
    }

    private func scheduleResponseTimeout() {
        responseTimeoutTask?.cancel()
        responseTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 30_000_000_000)
            } catch {
                return
            }
            self?.finishWithError(DoubaoDialogueError.timeout("response"))
        }
    }

    private func sendPayload(_ data: Data) async throws {
        try await webSocket?.send(.data(data))
    }

    private func startConnectionPayload() -> Data {
        calculatePayload(event: .startConnection, sessionID: nil, metadata: [:])
    }

    private func finishConnectionPayload() -> Data {
        calculatePayload(event: .finishConnection, sessionID: nil, metadata: [:])
    }

    private func startSessionPayload() -> Data {
        calculatePayload(event: .startSession, sessionID: sessionID, metadata: [
            "dialog": [
                "bot_name": config.botName,
                "system_role": config.systemRole,
                "extra": [
                    "input_mod": "audio_file",
                    "model": "O"
                ]
            ],
            "tts": [
                "speaker": config.speaker,
                "audio_config": [
                    "format": "pcm_s16le",
                    "sample_rate": 24000,
                    "channel": 1
                ]
            ],
            "asr": [
                "audio_info": [
                    "format": "pcm",
                    "sample_rate": 16000,
                    "channel": 1
                ],
                "extra": [
                    "end_smooth_window_ms": 1500
                ]
            ]
        ])
    }

    private func finishSessionPayload() -> Data {
        calculatePayload(event: .finishSession, sessionID: sessionID, metadata: [:])
    }

    private func chatTextQueryPayload(_ text: String) -> Data {
        calculatePayload(event: .chatTextQuery, sessionID: sessionID, metadata: [
            "content": text
        ])
    }

    private func recognizedText(from json: [String: Any]?) -> String? {
        guard let json else { return nil }

        if let results = json["results"] as? [[String: Any]] {
            let finalTexts = results.compactMap { item -> String? in
                item["text"] as? String
            }
            if let text = finalTexts.last, !text.isEmpty {
                return text
            }
        }

        if let utterances = json["utterances"] as? [[String: Any]] {
            let texts = utterances.compactMap { $0["text"] as? String }.filter { !$0.isEmpty }
            if let text = texts.last {
                return text
            }
        }

        return json["text"] as? String
    }

    private func taskRequestPayload(_ audio: Data) -> Data {
        var payload = Data([0x11, 0x24, 0x00, 0x00])
        payload.appendUInt32(EventSend.taskRequest.rawValue)
        payload.appendStringWithLength(sessionID)
        payload.appendUInt32(UInt32(audio.count))
        payload.append(audio)
        return payload
    }

    private func calculatePayload(event: EventSend, sessionID: String?, metadata: [String: Any]) -> Data {
        var payload = Data([0x11, 0x14, 0x10, 0x00])
        payload.appendUInt32(event.rawValue)
        if let sessionID {
            payload.appendStringWithLength(sessionID)
        }
        let json = (try? JSONSerialization.data(withJSONObject: metadata)) ?? Data("{}".utf8)
        payload.appendUInt32(UInt32(json.count))
        payload.append(json)
        return payload
    }

    private func parseResponse(_ data: Data) throws -> ParsedDoubaoResponse {
        guard data.count >= 8 else {
            NSLog("CatCompanion: Doubao invalid response too short bytes=%d", data.count)
            throw DoubaoDialogueError.invalidResponse
        }
        let headerWords = Int(data[0] & 0x0F)
        let headerBytes = headerWords * 4
        let messageType = (data[1] >> 4) & 0x0F
        let flags = data[1] & 0x0F
        let serialization = (data[2] >> 4) & 0x0F

        guard headerBytes >= 4, data.count >= headerBytes else {
            NSLog("CatCompanion: Doubao invalid header bytes=%d headerBytes=%d", data.count, headerBytes)
            throw DoubaoDialogueError.invalidResponse
        }

        var offset = headerBytes
        var event: UInt32 = 0
        if flags == 4 {
            guard data.count >= offset + 4 else {
                NSLog("CatCompanion: Doubao invalid event field bytes=%d offset=%d", data.count, offset)
                throw DoubaoDialogueError.invalidResponse
            }
            event = data.readUInt32(at: offset)
            offset += 4
        }

        if messageType == 15 {
            guard data.count >= offset + 8 else {
                NSLog("CatCompanion: Doubao invalid error response bytes=%d offset=%d", data.count, offset)
                throw DoubaoDialogueError.invalidResponse
            }
            let code = data.readUInt32(at: offset)
            let length = Int(data.readUInt32(at: offset + 4))
            offset += 8
            guard data.count >= offset + length else {
                NSLog("CatCompanion: Doubao invalid error payload bytes=%d payloadLength=%d", data.count, length)
                throw DoubaoDialogueError.invalidResponse
            }
            let payload = data[offset..<(offset + length)]
            return ParsedDoubaoResponse(event: code, payload: Data(payload), json: parseJSONPayload(payload, serialization: serialization))
        }

        var session = ""
        if data.count >= offset + 4 {
            let sessionLength = Int(data.readUInt32(at: offset))
            if sessionLength > 0, data.count >= offset + 4 + sessionLength {
                offset += 4
                let sessionData = data[offset..<(offset + sessionLength)]
                session = String(data: Data(sessionData), encoding: .utf8) ?? ""
                offset += sessionLength
            }
        }

        guard data.count >= offset + 4 else {
            NSLog(
                "CatCompanion: Doubao packet without payload length type=%d flags=%d serialization=%d event=%d session=%@ bytes=%d offset=%d",
                messageType,
                flags,
                serialization,
                event,
                session,
                data.count,
                offset
            )
            return ParsedDoubaoResponse(event: event, payload: Data(), json: nil)
        }

        let payloadLength = Int(data.readUInt32(at: offset))
        offset += 4
        guard data.count >= offset + payloadLength else {
            NSLog(
                "CatCompanion: Doubao invalid payload type=%d flags=%d serialization=%d event=%d session=%@ bytes=%d payloadLength=%d offset=%d",
                messageType,
                flags,
                serialization,
                event,
                session,
                data.count,
                payloadLength,
                offset
            )
            throw DoubaoDialogueError.invalidResponse
        }
        let payload = data[offset..<(offset + payloadLength)]

        let parsed = ParsedDoubaoResponse(event: event, payload: Data(payload), json: parseJSONPayload(payload, serialization: serialization))
        NSLog(
            "CatCompanion: Doubao packet type=%d flags=%d serialization=%d event=%d session=%@ payloadBytes=%d",
            messageType,
            flags,
            serialization,
            event,
            session,
            parsed.payload.count
        )

        return parsed
    }

    private func parseJSONPayload(_ payload: Data.SubSequence, serialization: UInt8) -> [String: Any]? {
        guard serialization == 1, !payload.isEmpty else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(payload)) as? [String: Any]
    }
}

extension DoubaoRealtimeDialogueClient: URLSessionWebSocketDelegate {
    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        NSLog("CatCompanion: Doubao websocket opened")
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard error != nil || !connectionStarted else { return }
        logHandshakeFailure(error)
        if let error {
            finishWithError(error)
        }
    }
}

private struct ParsedDoubaoResponse {
    let event: UInt32
    let payload: Data
    let json: [String: Any]?
}

enum DoubaoDialogueError: LocalizedError {
    case invalidEndpoint
    case invalidResponse
    case timeout(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Doubao endpoint is invalid."
        case .invalidResponse:
            return "Doubao response is invalid."
        case .timeout(let stage):
            return "Doubao \(stage) timed out."
        case .server(let message):
            return message
        }
    }
}

private extension Data {
    mutating func appendUInt32(_ value: UInt32) {
        var bigEndian = value.bigEndian
        append(Data(bytes: &bigEndian, count: MemoryLayout<UInt32>.size))
    }

    mutating func appendStringWithLength(_ string: String) {
        let data = Data(string.utf8)
        appendUInt32(UInt32(data.count))
        append(data)
    }

    func readUInt32(at offset: Int) -> UInt32 {
        var value: UInt32 = 0
        _ = withUnsafeBytes { rawBuffer in
            memcpy(&value, rawBuffer.baseAddress!.advanced(by: offset), MemoryLayout<UInt32>.size)
        }
        return UInt32(bigEndian: value)
    }
}
