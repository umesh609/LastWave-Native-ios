import Foundation

/// Listen Together WebSocket rooms (`wss://jam.clashgram.org/ws`).
public actor JamSessionService: JamSessionProtocol {
    public static let shared = JamSessionService()
    public static let defaultWSURL = "wss://jam.clashgram.org/ws"

    private let session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var roomCode: String?
    private var participants: [JamParticipant] = []

    public private(set) var onParticipantsUpdated: (@Sendable ([JamParticipant]) -> Void)?
    public private(set) var onRemotePlayback: (@Sendable (PlayableTrack?, Int64, Bool) -> Void)?

    public init() {}

    public func setHandlers(
        onParticipants: @escaping @Sendable ([JamParticipant]) -> Void,
        onRemotePlayback: @escaping @Sendable (PlayableTrack?, Int64, Bool) -> Void
    ) {
        self.onParticipantsUpdated = onParticipants
        self.onRemotePlayback = onRemotePlayback
    }

    public func currentRoomCode() -> String? { roomCode }
    public func currentParticipants() -> [JamParticipant] { participants }

    public func createRoom(displayName: String) async throws -> String {
        try await connect()
        let code = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)).uppercased()
        self.roomCode = code
        sendEnvelope(type: "create_room", payload: [
            "name": displayName,
            "room_mode": "collaborative"
        ])
        return code
    }

    public func joinRoom(code: String, displayName: String) async throws {
        let normalized = parseRoomCode(code)
        guard !normalized.isEmpty else {
            throw LastWaveError.invalidURL("Invalid Jam room code.")
        }
        try await connect()
        self.roomCode = normalized
        sendEnvelope(type: "join_room", payload: [
            "room_code": normalized,
            "name": displayName
        ])
    }

    public func leaveRoom() async {
        sendEnvelope(type: "leave_room", payload: [:])
        pingTask?.cancel()
        pingTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        roomCode = nil
        participants = []
        onParticipantsUpdated?([])
    }

    public func broadcastState(track: PlayableTrack?, positionMs: Int64, isPlaying: Bool) async {
        guard socket != nil, roomCode != nil else { return }
        var payload: [String: Any] = [
            "action": isPlaying ? "play" : "pause",
            "position_ms": positionMs,
            "client_time_ms": Int64(Date().timeIntervalSince1970 * 1000)
        ]
        if let track {
            payload["track"] = [
                "id": track.videoId ?? track.id,
                "title": track.title,
                "artist": track.artist,
                "artwork_url": track.artworkUrl ?? ""
            ]
        }
        sendEnvelope(type: "playback_action", payload: payload)
    }

    private func connect() async throws {
        guard let url = URL(string: Self.defaultWSURL) else {
            throw LastWaveError.invalidURL(Self.defaultWSURL)
        }
        await leaveRoom()
        let ws = session.webSocketTask(with: url)
        self.socket = ws
        ws.resume()

        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                await self?.sendEnvelope(type: "ping", payload: [:])
            }
        }
    }

    private func sendEnvelope(type: String, payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["type": type, "payload": payload]),
              let text = String(data: data, encoding: .utf8) else { return }
        socket?.send(.string(text)) { _ in }
    }

    private func receiveLoop() async {
        while let ws = socket {
            do {
                let message = try await ws.receive()
                if case .string(let text) = message {
                    handleFrame(text)
                }
            } catch {
                await leaveRoom()
                return
            }
        }
    }

    private func handleFrame(_ text: String) {
        guard let data = text.data(using: .utf8),
              let env = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = env["type"] as? String else { return }
        let p = env["payload"] as? [String: Any] ?? [:]

        switch type {
        case "room_created", "room_joined":
            if let code = p["room_code"] as? String, !code.isEmpty {
                self.roomCode = code
            }
            if let list = p["participants"] as? [[String: Any]] {
                participants = list.compactMap { row in
                    guard let id = row["user_id"] as? String else { return nil }
                    return JamParticipant(
                        id: id,
                        displayName: (row["name"] as? String) ?? "Listener",
                        isHost: (row["is_host"] as? Bool) ?? false,
                        avatarUrl: nil
                    )
                }
                onParticipantsUpdated?(participants)
            }
        case "playback_action":
            let action = (p["action"] as? String) ?? ""
            let positionMs = (p["position_ms"] as? NSNumber)?.int64Value ?? 0
            let isPlaying = action == "play" || action == "seek_play"
            var track: PlayableTrack?
            if let t = p["track"] as? [String: Any], let title = t["title"] as? String {
                track = PlayableTrack(
                    title: title,
                    artist: (t["artist"] as? String) ?? "",
                    artworkUrl: t["artwork_url"] as? String,
                    videoId: t["id"] as? String
                )
            }
            onRemotePlayback?(track, positionMs, isPlaying)
        default:
            break
        }
    }

    private func parseRoomCode(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let afterParam = trimmed.range(of: "code=", options: .caseInsensitive)
            .map { String(trimmed[$0.upperBound...]) } ?? trimmed
        return String(afterParam.prefix { $0 != "&" && $0 != "#" && !$0.isWhitespace }).uppercased()
    }
}
