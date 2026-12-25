import Foundation

/// Discord Rich Presence delivered over Gateway WebSocket (`wss://gateway.discord.gg/?v=10&encoding=json`).
public actor DiscordPresenceService: DiscordPresenceProtocol {
    public static let shared = DiscordPresenceService()

    private static let gatewayURL = "wss://gateway.discord.gg/?v=10&encoding=json"
    private static let logoURL = "https://raw.githubusercontent.com/Clash-Projects/LastWave-Native/main/assets/lastwave_logo.png"

    private let session = URLSession(configuration: .default)
    private let keychain: KeychainStore
    private var socket: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?
    private var isConnected = false
    private var socketGeneration: Int = 0
    private var awaitingHeartbeatAck = false
    private var lastSignature = ""
    private var lastPushDate = Date.distantPast

    public init(keychain: KeychainStore = .shared) {
        self.keychain = keychain
    }

    public func connectionStatus() -> Bool { isConnected }

    public func connect(token: String) async throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LastWaveError.unauthorized("Discord token is empty.")
        }
        try await keychain.setString(trimmed, forKey: CredentialKeys.discordToken)
        guard let url = URL(string: Self.gatewayURL) else {
            throw LastWaveError.invalidURL(Self.gatewayURL)
        }
        await disconnect()
        socketGeneration += 1
        let gen = socketGeneration
        let ws = session.webSocketTask(with: url)
        self.socket = ws
        ws.resume()
        isConnected = true

        sendJSON([
            "op": 2,
            "d": [
                "token": trimmed,
                "properties": [
                    "os": "iOS",
                    "browser": "LastWave",
                    "device": "LastWave"
                ],
                "intents": 0
            ]
        ])

        receiveTask = Task { [weak self] in
            await self?.receiveLoop(generation: gen)
        }
    }

    public func disconnect() async {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        isConnected = false
        awaitingHeartbeatAck = false
        lastSignature = ""
    }

    public func updatePresence(track: PlayableTrack?, isPlaying: Bool, positionMs: Int64) async {
        guard isConnected else { return }
        guard let track else {
            sendJSON(["op": 3, "d": ["since": NSNull(), "activities": [], "status": "online", "afk": false]])
            lastSignature = ""
            return
        }

        let signature = "\(track.id)|\(isPlaying)"
        if signature == lastSignature && Date().timeIntervalSince(lastPushDate) < 15 { return }
        lastSignature = signature
        lastPushDate = Date()

        let title = clip(track.title, limit: 120)
        let stateText = clip(isPlaying ? track.artist : "Paused · \(track.artist)", limit: 125)
        let artwork = if let candidate = track.artworkUrl, candidate.hasPrefix("http") { candidate } else { Self.logoURL }

        var activity: [String: Any] = [
            "type": 2, // Listening
            "name": "LastWave",
            "details": title,
            "state": stateText,
            "assets": [
                "large_image": artwork,
                "large_text": clip(track.album ?? title, limit: 120),
                "small_image": Self.logoURL,
                "small_text": isPlaying ? "LastWave · Playing" : "LastWave · Paused"
            ],
            "instance": true
        ]

        if isPlaying, let durationMs = track.durationMs, durationMs > 0 {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let clamped = min(durationMs, max(0, positionMs))
            let endMs = nowMs + (durationMs - clamped)
            activity["timestamps"] = [
                "start": (endMs - durationMs) / 1000,
                "end": endMs / 1000
            ]
        }

        sendJSON([
            "op": 3,
            "d": [
                "since": NSNull(),
                "activities": [activity],
                "status": "online",
                "afk": false
            ]
        ])
    }

    private func sendJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let text = String(data: data, encoding: .utf8) else { return }
        socket?.send(.string(text)) { _ in }
    }

    private func receiveLoop(generation: Int) async {
        while isConnected, socketGeneration == generation, let ws = socket {
            do {
                let message = try await ws.receive()
                guard socketGeneration == generation else { return }
                guard case .string(let text) = message,
                      let data = text.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let op = json["op"] as? Int else { continue }
                switch op {
                case 10:
                    if let intervalMs = (json["d"] as? [String: Any])?["heartbeat_interval"] as? Double {
                        awaitingHeartbeatAck = false
                        startHeartbeat(interval: max(5, intervalMs / 1000.0), generation: generation)
                    }
                case 11:
                    awaitingHeartbeatAck = false
                case 7, 9:
                    await disconnectIfCurrent(generation)
                    return
                default:
                    break
                }
            } catch {
                await disconnectIfCurrent(generation)
                return
            }
        }
    }

    private func startHeartbeat(interval: TimeInterval, generation: Int) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { return }
                let stale = await self.markHeartbeatSentAndCheckStale(generation: generation)
                if stale {
                    await self.disconnectIfCurrent(generation)
                    return
                }
            }
        }
    }

    private func markHeartbeatSentAndCheckStale(generation: Int) -> Bool {
        guard isConnected, socketGeneration == generation else { return true }
        if awaitingHeartbeatAck { return true }
        awaitingHeartbeatAck = true
        sendJSON(["op": 1, "d": NSNull()])
        return false
    }

    private func disconnectIfCurrent(_ generation: Int) async {
        guard socketGeneration == generation else { return }
        await disconnect()
    }

    private func clip(_ value: String, limit: Int) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > limit ? String(trimmed.prefix(limit - 1)) + "…" : trimmed
    }
}
