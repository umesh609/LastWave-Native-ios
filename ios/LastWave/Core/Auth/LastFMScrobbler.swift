import Foundation

public actor LastFMScrobbler: LastFMScrobblerProtocol {
    public static let shared = LastFMScrobbler()

    private static let baseURL = "https://ws.audioscrobbler.com/2.0/"
    private static let maxOfflineQueue = 500

    private struct PendingScrobble: Codable, Sendable {
        let artist: String
        let title: String
        let album: String?
        let timestampSec: Int
    }

    private let http: HTTPClient
    private let keychain: KeychainStore
    private var apiKey: String
    private var apiSecret: String
    private var lastNowPlayingKey: String?
    private var offlineQueue: [PendingScrobble] = []
    private var cooldownUntil: Date?

    public init(
        http: HTTPClient = .shared,
        keychain: KeychainStore = .shared,
        apiKey: String = "",
        apiSecret: String = ""
    ) {
        self.http = http
        self.keychain = keychain
        self.apiKey = apiKey.isEmpty ? (AppGroupSync.shared.defaults.string(forKey: "lastfm.api_key") ?? "") : apiKey
        self.apiSecret = apiSecret.isEmpty ? (AppGroupSync.shared.defaults.string(forKey: "lastfm.api_secret") ?? "") : apiSecret
    }

    public func configure(apiKey: String, apiSecret: String) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiSecret = apiSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        AppGroupSync.shared.defaults.set(self.apiKey, forKey: "lastfm.api_key")
        AppGroupSync.shared.defaults.set(self.apiSecret, forKey: "lastfm.api_secret")
    }

    public func authenticate(username: String, password: String) async throws -> String {
        guard !apiKey.isEmpty, !apiSecret.isEmpty else {
            throw LastWaveError.unauthorized("Configure Last.fm API key and secret before signing in.")
        }
        let params: [String: String] = [
            "method": "auth.getMobileSession",
            "api_key": apiKey,
            "username": username,
            "password": password
        ]
        guard let data = await signedPostData(params: params),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let session = json["session"] as? [String: Any],
              let sk = session["key"] as? String, !sk.isEmpty else {
            throw LastWaveError.unauthorized("Last.fm authentication failed.")
        }
        let resolvedUser = (session["name"] as? String) ?? username
        try await keychain.setString(sk, forKey: CredentialKeys.lastFmSessionKey)
        try await keychain.setString(resolvedUser, forKey: CredentialKeys.lastFmUsername)
        return sk
    }

    public func updateNowPlaying(_ track: PlayableTrack) async {
        guard track.mediaType == .song else { return }
        let key = "\(track.artist.lowercased())|\(track.title.lowercased())"
        guard key != lastNowPlayingKey,
              !apiKey.isEmpty, !apiSecret.isEmpty,
              let sk = await keychain.string(forKey: CredentialKeys.lastFmSessionKey), !sk.isEmpty else {
            return
        }
        var params: [String: String] = [
            "method": "track.updateNowPlaying",
            "api_key": apiKey,
            "sk": sk,
            "artist": track.artist,
            "track": track.title
        ]
        if let album = track.album, !album.isEmpty { params["album"] = album }
        if await signedPostData(params: params) != nil {
            lastNowPlayingKey = key
        }
    }

    public func scrobble(_ track: PlayableTrack, startedAt: Date) async {
        guard track.mediaType == .song,
              !apiKey.isEmpty, !apiSecret.isEmpty,
              let sk = await keychain.string(forKey: CredentialKeys.lastFmSessionKey), !sk.isEmpty else {
            return
        }
        await flushPending(sessionKey: sk)
        let ts = Int(startedAt.timeIntervalSince1970)
        var params: [String: String] = [
            "method": "track.scrobble",
            "api_key": apiKey,
            "sk": sk,
            "artist": track.artist,
            "track": track.title,
            "timestamp": "\(ts)"
        ]
        if let album = track.album, !album.isEmpty { params["album"] = album }
        if await signedPostData(params: params) == nil {
            offlineQueue.append(PendingScrobble(artist: track.artist, title: track.title, album: track.album, timestampSec: ts))
            if offlineQueue.count > Self.maxOfflineQueue {
                offlineQueue.removeFirst(offlineQueue.count - Self.maxOfflineQueue)
            }
        }
    }

    public static func sign(params: [String: String], secret: String) -> String {
        let excluded: Set<String> = ["format", "callback", "api_sig"]
        let base = params
            .filter { !excluded.contains($0.key) }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)\($0.value)" }
            .joined() + secret
        return CryptoHelpers.md5Hex(base)
    }

    private func flushPending(sessionKey: String) async {
        guard !offlineQueue.isEmpty else { return }
        let snapshot = offlineQueue
        offlineQueue.removeAll()
        for item in snapshot {
            var params: [String: String] = [
                "method": "track.scrobble",
                "api_key": apiKey,
                "sk": sessionKey,
                "artist": item.artist,
                "track": item.title,
                "timestamp": "\(item.timestampSec)"
            ]
            if let album = item.album { params["album"] = album }
            if await signedPostData(params: params) == nil {
                offlineQueue.append(item)
            }
        }
    }

    private func signedPostData(params: [String: String]) async -> Data? {
        if let cd = cooldownUntil, cd > Date() { return nil }
        var bodyParams = params
        bodyParams["api_sig"] = Self.sign(params: params, secret: apiSecret)
        bodyParams["format"] = "json"
        var comps = URLComponents()
        comps.queryItems = bodyParams.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = URL(string: Self.baseURL),
              let body = comps.percentEncodedQuery?.data(using: .utf8) else { return nil }
        do {
            let resp = try await http.send(
                url: url,
                method: "POST",
                headers: [
                    "Content-Type": "application/x-www-form-urlencoded",
                    "User-Agent": "LastWave-iOS/1.0"
                ],
                body: body
            )
            if resp.statusCode == 429 {
                cooldownUntil = Date().addingTimeInterval(15)
                return nil
            }
            return resp.isSuccess ? resp.data : nil
        } catch {
            return nil
        }
    }
}
