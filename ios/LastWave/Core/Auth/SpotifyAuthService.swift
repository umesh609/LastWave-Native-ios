import AuthenticationServices
import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
#endif

@MainActor
private final class WebAuthPresentationProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let anyWindow = scenes.flatMap(\.windows).first {
            return anyWindow
        }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
            return ASPresentationAnchor(windowScene: active)
        }
        return UIWindow()
        #else
        return ASPresentationAnchor()
        #endif
    }
}

private final class WebAuthSessionHolder: @unchecked Sendable {
    static let shared = WebAuthSessionHolder()

    private let lock = NSLock()
    private var activeSession: ASWebAuthenticationSession?
    private var presentationProvider: WebAuthPresentationProvider?

    func retain(_ session: ASWebAuthenticationSession, provider: WebAuthPresentationProvider) {
        lock.lock()
        activeSession = session
        presentationProvider = provider
        lock.unlock()
    }

    func clear() {
        lock.lock()
        activeSession = nil
        presentationProvider = nil
        lock.unlock()
    }
}

public actor SpotifyAuthService: SpotifyAuthProtocol {
    public static let shared = SpotifyAuthService()

    public static let callbackScheme = "lastwave"
    public static let redirectURI = "lastwave://callback"
    private static let authorizeURL = "https://accounts.spotify.com/authorize"
    private static let tokenURL = "https://accounts.spotify.com/api/token"
    private static let apiBase = "https://api.spotify.com/v1"
    private static let clientTokenURL = "https://clienttoken.spotify.com/v1/clienttoken"
    private static let serverTimeURL = "https://open.spotify.com/api/server-time"
    private static let sessionTokenURL = "https://open.spotify.com/api/token"
    private static let secretsDictURL = "https://raw.githubusercontent.com/xyloflake/spot-secrets-go/refs/heads/main/secrets/secretDict.json"
    private static let spotifyAppVersion = "1.2.62.476.g2ad6e7f3"
    private static let spotifyWebClientID = "d8a5ed958d274c2e8ee717e6a4b0971d"
    private static let webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
    private static let macUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36"
    private static let scopes = "user-library-read playlist-read-private playlist-read-collaborative user-read-private"

    private static let keyWebToken = "spotify.web_access_token"
    private static let keyWebExpires = "spotify.web_expires_at"
    private static let keyClientToken = "spotify.client_token"
    private static let keyClientTokenExpires = "spotify.client_token_expires"
    private static let keyDeviceId = "spotify.device_id"

    private let http: HTTPClient
    private let keychain: KeychainStore
    private var clientId: String

    public init(http: HTTPClient = .shared, keychain: KeychainStore = .shared, clientId: String = "") {
        self.http = http
        self.keychain = keychain
        self.clientId = clientId.isEmpty
            ? (AppGroupSync.shared.defaults.string(forKey: "spotify.client_id") ?? "")
            : clientId
    }

    public func setClientId(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.clientId = trimmed
        AppGroupSync.shared.defaults.set(trimmed, forKey: "spotify.client_id")
    }

    public func signInWithWebLogin() async throws -> AuthAccount {
        #if canImport(UIKit)
        let spdcCookie = try await SpotifyCookieWebAuthController.signIn()
        return try await importBearerOrSpDcCookie(spdcCookie)
        #else
        throw LastWaveError.unauthorized("Spotify web sign-in is only supported on iOS.")
        #endif
    }

    public func signInWithPKCE() async throws -> AuthAccount {
        guard !clientId.isEmpty else {
            throw LastWaveError.unauthorized("Configure your Spotify Client ID before signing in (Redirect URI: \(Self.redirectURI)).")
        }

        let verifier = CryptoHelpers.generateCodeVerifier()
        let challenge = CryptoHelpers.sha256Base64URL(verifier)
        let state = String(CryptoHelpers.generateCodeVerifier(byteCount: 18))

        var comps = URLComponents(string: Self.authorizeURL)!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes)
        ]
        guard let authURL = comps.url else {
            throw LastWaveError.invalidURL(Self.authorizeURL)
        }

        let callbackURL = try await authenticateWithSpotify(url: authURL)

        guard let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems else {
            throw LastWaveError.unauthorized("Malformed Spotify callback URL.")
        }
        if let err = items.first(where: { $0.name == "error" })?.value {
            throw LastWaveError.unauthorized("Spotify denied login: \(err)")
        }
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else {
            throw LastWaveError.unauthorized("Invalid Spotify OAuth state or missing code.")
        }

        try await exchangeToken(params: [
            "client_id": clientId,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": verifier
        ])
        return try await fetchCurrentProfile()
    }

    public func importBearerOrSpDcCookie(_ rawValue: String) async throws -> AuthAccount {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LastWaveError.unauthorized("Empty Spotify token or sp_dc cookie.")
        }

        if trimmed.contains("sp_dc=") || (!trimmed.hasPrefix("BQ") && trimmed.count > 80 && !trimmed.contains(" ")) {
            let cookieValue = trimmed.hasPrefix("sp_dc=")
                ? (String(trimmed.dropFirst("sp_dc=".count)).components(separatedBy: ";").first ?? trimmed)
                : trimmed
            let clean = cookieValue.trimmingCharacters(in: .whitespacesAndNewlines)
            try await keychain.setString(clean, forKey: CredentialKeys.spotifySpDcCookie)
            await keychain.removeValue(forKey: Self.keyWebToken)
            await keychain.removeValue(forKey: Self.keyWebExpires)

            guard let exchanged = await refreshSpDcPersonalToken(spdc: clean), !exchanged.isEmpty else {
                return AuthAccount(
                    provider: .spotify,
                    userId: "sp_dc",
                    displayName: "Spotify Web Session (Unverified)",
                    isPremium: false
                )
            }
            if let profile = try? await fetchCurrentProfile(tokenOverride: exchanged) {
                return profile
            }
            return AuthAccount(
                provider: .spotify,
                userId: "sp_dc",
                displayName: "Spotify Web Session",
                isPremium: false
            )
        }

        let token = trimmed.hasPrefix("Bearer ")
            ? String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            : trimmed
        try await keychain.setString(token, forKey: CredentialKeys.spotifyAccessToken)
        return try await fetchCurrentProfile()
    }

    public func validAccessTokenOrNil() async -> String? {
        if let token = try? await validAccessToken(), !token.isEmpty {
            return token
        }
        if let spdc = await keychain.string(forKey: CredentialKeys.spotifySpDcCookie), !spdc.isEmpty {
            return await refreshSpDcPersonalToken(spdc: spdc)
        }
        return nil
    }

    public func webAccessTokenOrNil() async -> String? {
        if let spdc = await keychain.string(forKey: CredentialKeys.spotifySpDcCookie),
           !spdc.isEmpty,
           let webToken = await refreshSpDcPersonalToken(spdc: spdc),
           !webToken.isEmpty {
            return webToken
        }
        return await validAccessTokenOrNil()
    }

    public func hasSavedSession() async -> Bool {
        if let token = await keychain.string(forKey: CredentialKeys.spotifyAccessToken), !token.isEmpty { return true }
        if let refresh = await keychain.string(forKey: CredentialKeys.spotifyRefreshToken), !refresh.isEmpty { return true }
        if let spdc = await keychain.string(forKey: CredentialKeys.spotifySpDcCookie), !spdc.isEmpty { return true }
        return false
    }

    public func restoreSavedAccount() async -> AuthAccount? {
        guard await hasSavedSession() else { return nil }
        return try? await fetchCurrentProfile()
    }

    public func webClientToken() async -> String? {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let cached = await keychain.string(forKey: Self.keyClientToken), !cached.isEmpty,
           let expStr = await keychain.string(forKey: Self.keyClientTokenExpires),
           let exp = Int64(expStr),
           nowMs < exp - 60_000 {
            return cached
        }

        let deviceId: String
        if let stored = await keychain.string(forKey: Self.keyDeviceId), !stored.isEmpty {
            deviceId = stored
        } else {
            deviceId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            try? await keychain.setString(deviceId, forKey: Self.keyDeviceId)
        }

        let payload: [String: Any] = [
            "client_data": [
                "client_version": Self.spotifyAppVersion,
                "client_id": Self.spotifyWebClientID,
                "js_sdk_data": [
                    "device_brand": "Apple",
                    "device_model": "unknown",
                    "os": "macos",
                    "os_version": "10.15.7",
                    "device_id": deviceId,
                    "device_type": "computer"
                ]
            ]
        ]

        guard let url = URL(string: Self.clientTokenURL),
              let body = try? JSONSerialization.data(withJSONObject: payload),
              let resp = try? await http.send(
                url: url,
                method: "POST",
                headers: [
                    "User-Agent": Self.macUA,
                    "Content-Type": "application/json",
                    "Accept": "application/json"
                ],
                body: body
              ),
              resp.isSuccess,
              let obj = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let granted = obj["granted_token"] as? [String: Any],
              let token = granted["token"] as? String, !token.isEmpty else {
            return nil
        }

        let ttlSec = (granted["expires_after_seconds"] as? NSNumber)?.int64Value ?? 7_200
        try? await keychain.setString(token, forKey: Self.keyClientToken)
        try? await keychain.setString("\(nowMs + ttlSec * 1000)", forKey: Self.keyClientTokenExpires)
        return token
    }

    private static let pathfinderV2Endpoint = "https://api-partner.spotify.com/pathfinder/v2/query"
    private static let pathfinderEndpoint = "https://api-partner.spotify.com/pathfinder/v1/query"
    private static let hashLibraryV3 = "390c78e5b951029bad359785e69b07b536a509c581cbcd0aded5e5067f187455"
    private static let hashFetchLibraryTracks = "087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240"
    private static let hashFetchPlaylist = "7982b11e21535cd2594badc40030b745671b61a1fa66766e569d45e6364f3422"
    private static let maxLikedSongs = 10_000
    private static let maxPlaylists = 500
    private static let maxPlaylistTracks = 10_000
    private static let playlistFetchConcurrency = 4

    private struct SpotifyPlaylistShell: Sendable {
        let id: String
        let title: String
        let description: String?
        let artworkUrl: URL?
        let reportedTotal: Int
    }

    private func sendSpotifyGET(url: URL, token: String) async throws -> HTTPResponse {
        var activeToken = token
        var resp = try await http.send(url: url, headers: ["Authorization": "Bearer \(activeToken)"])
        if resp.statusCode == 401,
           let spdc = await keychain.string(forKey: CredentialKeys.spotifySpDcCookie),
           !spdc.isEmpty {
            await keychain.removeValue(forKey: Self.keyWebToken)
            await keychain.removeValue(forKey: Self.keyWebExpires)
            if let refreshed = await refreshSpDcPersonalToken(spdc: spdc), !refreshed.isEmpty {
                activeToken = refreshed
                resp = try await http.send(url: url, headers: ["Authorization": "Bearer \(activeToken)"])
            }
        }
        if resp.statusCode == 429 {
            let retryRaw = resp.headers["retry-after"].flatMap(Double.init) ?? 1.5
            let waitSec = max(0.5, min(3.0, retryRaw))
            try? await Task.sleep(for: .seconds(waitSec))
            return try await http.send(url: url, headers: ["Authorization": "Bearer \(activeToken)"])
        }
        return resp
    }

    public func fetchLikedSongs() async throws -> [PlayableTrack] {
        let token = try await validAccessToken()
        var tracks: [PlayableTrack] = []
        var seenTrackKeys = Set<String>()
        var seenURLs = Set<String>()
        var nextURL: URL? = URL(string: "\(Self.apiBase)/me/tracks?limit=50")

        do {
            while let url = nextURL, tracks.count < Self.maxLikedSongs {
                guard seenURLs.insert(url.absoluteString).inserted else { break }
                let resp = try await sendSpotifyGET(url: url, token: token)
                guard resp.isSuccess else {
                    throw LastWaveError.httpError(statusCode: resp.statusCode, message: "Spotify Liked Songs fetch failed")
                }
                guard let json = try JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                      let items = json["items"] as? [[String: Any]], !items.isEmpty else { break }

                for item in items {
                    if let trackObj = (item["item"] as? [String: Any]) ?? (item["track"] as? [String: Any]),
                       let parsed = parseSpotifyTrack(trackObj) {
                        let key = parsed.internalTrackId ?? "\(parsed.title.lowercased())|\(parsed.artist.lowercased())"
                        if seenTrackKeys.insert(key).inserted {
                            tracks.append(parsed)
                        }
                    }
                }
                nextURL = (json["next"] as? String).flatMap(URL.init(string:))
            }
            return tracks
        } catch {
            if let pfTracks = await fetchLikedSongsPathfinder(token: token), pfTracks.count > tracks.count {
                return pfTracks
            }
            if !tracks.isEmpty {
                return tracks
            }
            throw error
        }
    }

    public func fetchPlaylists() async throws -> [SyncedPlaylist] {
        let token = try await validAccessToken()
        var shells: [SpotifyPlaylistShell] = []
        var seenIds = Set<String>()
        var seenURLs = Set<String>()
        var nextURL: URL? = URL(string: "\(Self.apiBase)/me/playlists?limit=50")
        var didFetchFirstPage = false

        while let url = nextURL, shells.count < Self.maxPlaylists {
            guard seenURLs.insert(url.absoluteString).inserted else { break }
            let resp = try await sendSpotifyGET(url: url, token: token)
            if !resp.isSuccess {
                if !didFetchFirstPage {
                    if let pfPlaylists = await fetchPlaylistsPathfinder(token: token), !pfPlaylists.isEmpty {
                        return pfPlaylists
                    }
                    throw LastWaveError.httpError(statusCode: resp.statusCode, message: "Spotify playlists fetch failed")
                }
                break
            }
            didFetchFirstPage = true
            guard let json = try JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let items = json["items"] as? [[String: Any]], !items.isEmpty else { break }

            for item in items {
                guard let id = item["id"] as? String,
                      let name = item["name"] as? String,
                      seenIds.insert(id).inserted else { continue }
                let images = item["images"] as? [[String: Any]] ?? []
                let art = (images.first?["url"] as? String).flatMap(URL.init(string:))
                let total = ((item["items"] as? [String: Any])?["total"] as? Int)
                    ?? ((item["tracks"] as? [String: Any])?["total"] as? Int)
                    ?? 0
                shells.append(SpotifyPlaylistShell(
                    id: id,
                    title: name,
                    description: item["description"] as? String,
                    artworkUrl: art,
                    reportedTotal: total
                ))
            }
            nextURL = (json["next"] as? String).flatMap(URL.init(string:))
        }

        return await populatePlaylistTracks(for: shells, token: token)
    }

    private func populatePlaylistTracks(for shells: [SpotifyPlaylistShell], token: String) async -> [SyncedPlaylist] {
        guard !shells.isEmpty else { return [] }
        var tracksById: [String: [PlayableTrack]] = [:]
        var start = 0
        while start < shells.count {
            let end = min(start + Self.playlistFetchConcurrency, shells.count)
            let batch = Array(shells[start..<end])
            await withTaskGroup(of: (String, [PlayableTrack]).self) { group in
                for shell in batch {
                    let playlistId = shell.id
                    group.addTask {
                        let tracks = (try? await self.fetchPlaylistTracks(playlistId: playlistId, token: token)) ?? []
                        return (playlistId, tracks)
                    }
                }
                for await (playlistId, tracks) in group {
                    tracksById[playlistId] = tracks
                }
            }
            start = end
        }
        return shells.map { shell in
            let tracks = tracksById[shell.id] ?? []
            return SyncedPlaylist(
                id: "sp:\(shell.id)",
                provider: .spotify,
                title: shell.title,
                description: shell.description,
                artworkUrl: shell.artworkUrl,
                trackCount: max(shell.reportedTotal, tracks.count),
                tracks: tracks
            )
        }
    }

    private func pathfinderQuery(operation: String, hash: String, variables: [String: Any], token: String) async -> [String: Any]? {
        var baseHeaders: [String: String] = [
            "Authorization": "Bearer \(token)",
            "User-Agent": Self.webUA,
            "Accept": "application/json",
            "App-Platform": "WebPlayer",
            "Spotify-App-Version": Self.spotifyAppVersion,
            "Origin": "https://open.spotify.com",
            "Referer": "https://open.spotify.com/"
        ]
        if let clientToken = await webClientToken(), !clientToken.isEmpty {
            baseHeaders["Client-Token"] = clientToken
        }

        if let v2URL = URL(string: Self.pathfinderV2Endpoint) {
            let payload: [String: Any] = [
                "variables": variables,
                "operationName": operation,
                "extensions": ["persistedQuery": ["version": 1, "sha256Hash": hash]]
            ]
            if let body = try? JSONSerialization.data(withJSONObject: payload) {
                var v2Headers = baseHeaders
                v2Headers["Content-Type"] = "application/json;charset=UTF-8"
                if let resp = try? await http.send(url: v2URL, method: "POST", headers: v2Headers, body: body),
                   resp.isSuccess,
                   let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                   root["data"] != nil {
                    return root
                }
            }
        }

        guard let varsData = try? JSONSerialization.data(withJSONObject: variables),
              let varsStr = String(data: varsData, encoding: .utf8),
              var comps = URLComponents(string: Self.pathfinderEndpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "operationName", value: operation),
            URLQueryItem(name: "variables", value: varsStr),
            URLQueryItem(name: "extensions", value: "{\"persistedQuery\":{\"version\":1,\"sha256Hash\":\"\(hash)\"}}")
        ]
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: baseHeaders),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              root["data"] != nil else { return nil }
        return root
    }

    private func fetchPlaylistTracksPathfinder(playlistId: String, token: String) async -> [PlayableTrack] {
        var tracks: [PlayableTrack] = []
        var offset = 0
        let pageSize = 100
        var totalCount: Int?

        while offset < Self.maxPlaylistTracks {
            guard let root = await pathfinderQuery(
                operation: "fetchPlaylist",
                hash: Self.hashFetchPlaylist,
                variables: [
                    "uri": "spotify:playlist:\(playlistId)",
                    "offset": offset,
                    "limit": pageSize,
                    "enableWatchFeedEntrypoint": false
                ],
                token: token
            ),
            let content = (((root["data"] as? [String: Any])?["playlistV2"] as? [String: Any])?["content"] as? [String: Any]),
            let items = content["items"] as? [[String: Any]] else {
                break
            }
            if totalCount == nil {
                totalCount = (content["totalCount"] as? NSNumber)?.intValue
            }
            guard !items.isEmpty else { break }

            for entry in items {
                if let parsed = parsePathfinderTrackEntry(entry["itemV2"] as? [String: Any])
                    ?? parsePathfinderTrackEntry(entry["item"] as? [String: Any]) {
                    tracks.append(parsed)
                }
            }
            offset += items.count
            if let totalCount, offset >= totalCount { break }
            if items.count < pageSize { break }
        }
        return tracks
    }

    private func parsePathfinderTrackEntry(_ container: [String: Any]?) -> PlayableTrack? {
        guard let data = (container?["data"] as? [String: Any]) ?? container,
              let name = data["name"] as? String else { return nil }
        let uri = (data["_uri"] as? String) ?? (data["uri"] as? String) ?? ""
        if !uri.isEmpty && !uri.hasPrefix("spotify:track:") && !uri.hasPrefix("spotify:local:") {
            return nil
        }
        let id = uri.hasPrefix("spotify:track:") ? uri.replacingOccurrences(of: "spotify:track:", with: "") : nil
        let artistItems = ((data["artists"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        let artist = artistItems.compactMap { ($0["profile"] as? [String: Any])?["name"] as? String }.joined(separator: ", ")
        let albumObj = data["albumOfTrack"] as? [String: Any]
        let album = albumObj?["name"] as? String
        let artSources = ((albumObj?["coverArt"] as? [String: Any])?["sources"] as? [[String: Any]]) ?? []
        let artwork = artSources.last?["url"] as? String
        let durationMs = ((data["trackDuration"] as? [String: Any])?["totalMilliseconds"] as? NSNumber)?.int64Value
            ?? ((data["duration"] as? [String: Any])?["totalMilliseconds"] as? NSNumber)?.int64Value
        return PlayableTrack(
            title: name,
            artist: artist,
            album: album,
            artworkUrl: artwork,
            internalTrackId: id.map { "sp:\($0)" },
            durationMs: durationMs,
            mediaType: .song
        )
    }

    private func fetchLikedSongsPathfinder(token: String) async -> [PlayableTrack]? {
        var collected: [PlayableTrack] = []
        var seenTrackKeys = Set<String>()
        var offset = 0
        let pageSize = 50
        var totalCount: Int?
        var succeededAnyPage = false

        while offset < Self.maxLikedSongs {
            guard let root = await pathfinderQuery(
                operation: "fetchLibraryTracks",
                hash: Self.hashFetchLibraryTracks,
                variables: ["offset": offset, "limit": pageSize],
                token: token
            ),
            let tracksObj = ((root["data"] as? [String: Any])?["me"] as? [String: Any])
                .flatMap({ ($0["library"] as? [String: Any])?["tracks"] as? [String: Any] }),
            let items = tracksObj["items"] as? [[String: Any]] else {
                break
            }
            succeededAnyPage = true
            if totalCount == nil {
                totalCount = (tracksObj["totalCount"] as? NSNumber)?.intValue
            }
            guard !items.isEmpty else { break }

            for entry in items {
                let track = (entry["track"] as? [String: Any])?["data"] as? [String: Any]
                guard let name = track?["name"] as? String else { continue }
                let uri = track?["_uri"] as? String ?? track?["uri"] as? String
                let id = uri?.replacingOccurrences(of: "spotify:track:", with: "")
                let artistItems = ((track?["artists"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
                let artist = artistItems.compactMap { ($0["profile"] as? [String: Any])?["name"] as? String }.joined(separator: ", ")
                let album = ((track?["albumOfTrack"] as? [String: Any])?["name"] as? String)
                let artSources = (((track?["albumOfTrack"] as? [String: Any])?["coverArt"] as? [String: Any])?["sources"] as? [[String: Any]]) ?? []
                let artwork = artSources.last?["url"] as? String
                let durationMs = ((track?["duration"] as? [String: Any])?["totalMilliseconds"] as? NSNumber)?.int64Value
                let parsed = PlayableTrack(
                    title: name,
                    artist: artist,
                    album: album,
                    artworkUrl: artwork,
                    internalTrackId: id.map { "sp:\($0)" },
                    durationMs: durationMs
                )
                let key = parsed.internalTrackId ?? "\(parsed.title.lowercased())|\(parsed.artist.lowercased())"
                if seenTrackKeys.insert(key).inserted {
                    collected.append(parsed)
                }
            }
            offset += items.count
            if let totalCount, offset >= totalCount { break }
            if items.count < pageSize { break }
        }
        return succeededAnyPage ? collected : nil
    }

    private func fetchPlaylistsPathfinder(token: String) async -> [SyncedPlaylist]? {
        var shells: [SpotifyPlaylistShell] = []
        var seenIds = Set<String>()
        var offset = 0
        let pageSize = 50
        var totalCount: Int?
        var succeededAnyPage = false

        while offset < Self.maxPlaylists {
            guard let root = await pathfinderQuery(
                operation: "libraryV3",
                hash: Self.hashLibraryV3,
                variables: [
                    "filters": ["Playlists"],
                    "order": NSNull(),
                    "textFilter": "",
                    "features": ["LIKED_SONGS", "YOUR_EPISODES_V2"],
                    "limit": pageSize,
                    "offset": offset,
                    "flatten": true,
                    "expandedFolders": [String](),
                    "folderUri": NSNull(),
                    "includeFoldersWhenFlattening": true
                ],
                token: token
            ),
            let libraryObj = (((root["data"] as? [String: Any])?["me"] as? [String: Any])?["libraryV3"] as? [String: Any]),
            let items = libraryObj["items"] as? [[String: Any]] else {
                break
            }
            succeededAnyPage = true
            if totalCount == nil {
                totalCount = (libraryObj["totalCount"] as? NSNumber)?.intValue
            }
            guard !items.isEmpty else { break }

            for entry in items {
                let data = (entry["item"] as? [String: Any])?["data"] as? [String: Any]
                guard let name = data?["name"] as? String,
                      let uri = data?["uri"] as? String,
                      uri.hasPrefix("spotify:playlist:") else { continue }
                let id = uri.replacingOccurrences(of: "spotify:playlist:", with: "")
                guard !id.isEmpty, seenIds.insert(id).inserted else { continue }
                let sources = ((((data?["images"] as? [String: Any])?["items"] as? [[String: Any]])?.first)?["sources"] as? [[String: Any]]) ?? []
                let art = (sources.first?["url"] as? String).flatMap(URL.init(string:))
                shells.append(SpotifyPlaylistShell(
                    id: id,
                    title: name,
                    description: data?["description"] as? String,
                    artworkUrl: art,
                    reportedTotal: 0
                ))
            }
            offset += items.count
            if let totalCount, offset >= totalCount { break }
            if items.count < pageSize { break }
        }
        guard succeededAnyPage else { return nil }
        return await populatePlaylistTracks(for: shells, token: token)
    }

    public func signOut() async {
        for key in [
            CredentialKeys.spotifyAccessToken,
            CredentialKeys.spotifyRefreshToken,
            CredentialKeys.spotifyTokenExpiry,
            CredentialKeys.spotifySpDcCookie,
            Self.keyWebToken,
            Self.keyWebExpires,
            Self.keyClientToken,
            Self.keyClientTokenExpires
        ] {
            await keychain.removeValue(forKey: key)
        }
    }


    private func refreshSpDcPersonalToken(spdc: String) async -> String? {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let cached = await keychain.string(forKey: Self.keyWebToken), cached.count >= 100,
           let expStr = await keychain.string(forKey: Self.keyWebExpires),
           let exp = Int64(expStr),
           nowMs < exp - 60_000 {
            return cached
        }

        guard let secret = await fetchLiveTotpSecret() else { return nil }
        let decodedDigits = secret.bytes.enumerated().map { idx, val in String(val ^ ((idx % 33) + 9)) }.joined()
        let keyData = Data(decodedDigits.utf8)

        let baseHeaders: [String: String] = [
            "User-Agent": Self.webUA,
            "Cookie": "sp_dc=\(spdc)",
            "App-platform": "WebPlayer",
            "Spotify-App-Version": Self.spotifyAppVersion,
            "Origin": "https://open.spotify.com",
            "Referer": "https://open.spotify.com/",
            "Accept": "application/json"
        ]

        var serverSec = Int64(Date().timeIntervalSince1970)
        if let stURL = URL(string: Self.serverTimeURL),
           let stResp = try? await http.send(url: stURL, headers: baseHeaders),
           stResp.isSuccess,
           let obj = try? JSONSerialization.jsonObject(with: stResp.data) as? [String: Any],
           let st = (obj["serverTime"] as? NSNumber)?.int64Value {
            serverSec = st
        }
        let clientSec = Int64(Date().timeIntervalSince1970)
        let otpClient = Self.generateTOTP(key: keyData, timestampSeconds: clientSec)
        let otpServer = Self.generateTOTP(key: keyData, timestampSeconds: serverSec)

        for reason in ["transport", "init"] {
            let urlString = "\(Self.sessionTokenURL)?reason=\(reason)&productType=web-player&totp=\(otpClient)&totpServer=\(otpServer)&totpVer=\(secret.version)"
            guard let url = URL(string: urlString),
                  let resp = try? await http.send(url: url, headers: baseHeaders),
                  resp.isSuccess,
                  let obj = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let access = obj["accessToken"] as? String,
                  access.count >= 100,
                  (obj["isAnonymous"] as? Bool) != true else { continue }
            let exp = (obj["accessTokenExpirationTimestampMs"] as? NSNumber)?.int64Value ?? (nowMs + 3_600_000)
            try? await keychain.setString(access, forKey: Self.keyWebToken)
            try? await keychain.setString("\(exp)", forKey: Self.keyWebExpires)
            return access
        }
        return nil
    }

    private func fetchLiveTotpSecret() async -> (bytes: [Int], version: Int)? {
        if let pageURL = URL(string: "https://open.spotify.com/"),
           let pageResp = try? await http.send(url: pageURL, headers: ["User-Agent": Self.webUA]),
           pageResp.isSuccess,
           let html = String(data: pageResp.data, encoding: .utf8),
           let bundleRx = try? NSRegularExpression(pattern: #"https://open\.spotifycdn\.com/cdn/build/web-player/[A-Za-z0-9._~-]+\.(?:js|mjs)"#),
           let secretRx = try? NSRegularExpression(pattern: #"secret:\s*['"]([^'"]+)['"]\s*,\s*version:\s*(\d+)"#) {
            let matches = bundleRx.matches(in: html, range: NSRange(html.startIndex..., in: html))
            var seen = Set<String>()
            for match in matches.prefix(6) {
                guard let range = Range(match.range, in: html) else { continue }
                let bStr = String(html[range])
                guard seen.insert(bStr).inserted,
                      let bURL = URL(string: bStr),
                      let jsResp = try? await http.send(
                        url: bURL,
                        headers: ["User-Agent": Self.webUA, "Referer": "https://open.spotify.com/"],
                        timeout: 15
                      ),
                      jsResp.isSuccess,
                      let js = String(data: jsResp.data, encoding: .utf8) else { continue }

                let sMatches = secretRx.matches(in: js, range: NSRange(js.startIndex..., in: js))
                let best = sMatches.compactMap { sm -> ([Int], Int)? in
                    guard let r1 = Range(sm.range(at: 1), in: js),
                          let r2 = Range(sm.range(at: 2), in: js),
                          let ver = Int(js[r2]) else { return nil }
                    return (Array(String(js[r1]).utf8).map(Int.init), ver)
                }.max { $0.1 < $1.1 }
                if let best { return best }
            }
        }

        guard let url = URL(string: Self.secretsDictURL),
              let resp = try? await http.send(url: url, headers: ["User-Agent": Self.webUA]),
              resp.isSuccess,
              let dict = try? JSONSerialization.jsonObject(with: resp.data) as? [String: [Int]],
              let latest = dict.keys.compactMap(Int.init).max(),
              let arr = dict[String(latest)] else {
            return nil
        }
        return (arr, latest)
    }

    private static func generateTOTP(key: Data, timestampSeconds: Int64) -> String {
        let counter = (timestampSeconds / 30).bigEndian
        let counterData = withUnsafeBytes(of: counter) { Data($0) }
        let symKey = SymmetricKey(data: key)
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: symKey))
        let offset = Int(mac[mac.count - 1] & 0x0F)
        let binary = (UInt32(mac[offset] & 0x7F) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
        return String(format: "%06u", binary % 1_000_000)
    }


    private func fetchPlaylistTracks(playlistId: String, token: String) async throws -> [PlayableTrack] {
        let restEndpoints = [
            "\(Self.apiBase)/playlists/\(playlistId)/items?limit=100",
            "\(Self.apiBase)/playlists/\(playlistId)/tracks?limit=100"
        ]
        var bestTracks: [PlayableTrack] = []

        for initial in restEndpoints {
            var tracks: [PlayableTrack] = []
            var seenURLs = Set<String>()
            var nextURL: URL? = URL(string: initial)
            var didSucceed = false

            while let url = nextURL, tracks.count < Self.maxPlaylistTracks {
                guard seenURLs.insert(url.absoluteString).inserted else { break }
                let resp = try await sendSpotifyGET(url: url, token: token)
                guard resp.isSuccess,
                      let json = try JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                      let items = json["items"] as? [[String: Any]] else {
                    break
                }
                didSucceed = true
                if items.isEmpty { break }

                for entry in items {
                    if let trackObj = (entry["item"] as? [String: Any]) ?? (entry["track"] as? [String: Any]),
                       let parsed = parseSpotifyTrack(trackObj) {
                        tracks.append(parsed)
                    }
                }
                nextURL = (json["next"] as? String).flatMap(URL.init(string:))
            }
            if tracks.count > bestTracks.count {
                bestTracks = tracks
            }
            if didSucceed && !bestTracks.isEmpty {
                return bestTracks
            }
        }

        let pfTracks = await fetchPlaylistTracksPathfinder(playlistId: playlistId, token: token)
        return pfTracks.count > bestTracks.count ? pfTracks : bestTracks
    }

    private func fetchCurrentProfile(tokenOverride: String? = nil) async throws -> AuthAccount {
        let token: String
        if let tokenOverride, !tokenOverride.isEmpty {
            token = tokenOverride
        } else {
            token = try await validAccessToken()
        }
        guard let url = URL(string: "\(Self.apiBase)/me") else {
            throw LastWaveError.invalidURL("\(Self.apiBase)/me")
        }
        let resp = try await http.send(url: url, headers: ["Authorization": "Bearer \(token)"])
        guard resp.isSuccess,
              let json = try JSONSerialization.jsonObject(with: resp.data) as? [String: Any] else {
            throw LastWaveError.unauthorized("Spotify token rejected (HTTP \(resp.statusCode)).")
        }
        let id = (json["id"] as? String) ?? "spotify_user"
        let display = (json["display_name"] as? String) ?? id
        let images = json["images"] as? [[String: Any]] ?? []
        let avatar = (images.first?["url"] as? String).flatMap(URL.init(string:))
        let isPremium = (json["product"] as? String)?.lowercased() == "premium"
        return AuthAccount(provider: .spotify, userId: id, displayName: display, avatarUrl: avatar, isPremium: isPremium)
    }

    private func validAccessToken() async throws -> String {
        if let token = await keychain.string(forKey: CredentialKeys.spotifyAccessToken), !token.isEmpty {
            if let expStr = await keychain.string(forKey: CredentialKeys.spotifyTokenExpiry),
               let exp = Double(expStr),
               Date().timeIntervalSince1970 < exp - 60 {
                return token
            }
            if let refresh = await keychain.string(forKey: CredentialKeys.spotifyRefreshToken),
               !refresh.isEmpty, !clientId.isEmpty {
                try await exchangeToken(params: [
                    "client_id": clientId,
                    "grant_type": "refresh_token",
                    "refresh_token": refresh
                ])
                if let refreshed = await keychain.string(forKey: CredentialKeys.spotifyAccessToken) {
                    return refreshed
                }
            }
            return token
        }
        if let spdc = await keychain.string(forKey: CredentialKeys.spotifySpDcCookie),
           !spdc.isEmpty,
           let webToken = await refreshSpDcPersonalToken(spdc: spdc) {
            return webToken
        }
        throw LastWaveError.unauthorized("Not signed in to Spotify.")
    }

    private func exchangeToken(params: [String: String]) async throws {
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = URL(string: Self.tokenURL),
              let body = comps.percentEncodedQuery?.data(using: .utf8) else {
            throw LastWaveError.invalidURL(Self.tokenURL)
        }
        let resp = try await http.send(
            url: url,
            method: "POST",
            headers: ["Content-Type": "application/x-www-form-urlencoded"],
            body: body
        )
        guard resp.isSuccess,
              let json = try JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw LastWaveError.unauthorized("Spotify token exchange failed (HTTP \(resp.statusCode)).")
        }
        try await keychain.setString(access, forKey: CredentialKeys.spotifyAccessToken)
        if let refresh = json["refresh_token"] as? String {
            try await keychain.setString(refresh, forKey: CredentialKeys.spotifyRefreshToken)
        }
        let expiresIn = (json["expires_in"] as? Double) ?? 3600
        try await keychain.setString("\(Date().timeIntervalSince1970 + expiresIn)", forKey: CredentialKeys.spotifyTokenExpiry)
    }

    private func parseSpotifyTrack(_ json: [String: Any]) -> PlayableTrack? {
        guard let name = json["name"] as? String else { return nil }
        let id = json["id"] as? String
        let artists = (json["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
        let albumObj = json["album"] as? [String: Any]
        let images = albumObj?["images"] as? [[String: Any]] ?? []
        let artwork = images.first?["url"] as? String
        let durationMs = (json["duration_ms"] as? NSNumber)?.int64Value
        let explicit = (json["explicit"] as? Bool) ?? false
        return PlayableTrack(
            title: name,
            artist: artists,
            album: albumObj?["name"] as? String,
            artworkUrl: artwork,
            internalTrackId: id.map { "sp:\($0)" },
            durationMs: durationMs,
            mediaType: .song,
            isExplicit: explicit
        )
    }

    public static var isRunningInLiveContainer: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["LC_HOME_PATH"] != nil { return true }
        if let bundleID = Bundle.main.bundleIdentifier?.lowercased(), bundleID.contains("livecontainer") {
            return true
        }
        if Bundle.main.bundlePath.range(of: "livecontainer", options: .caseInsensitive) != nil {
            return true
        }
        if NSHomeDirectory().range(of: "livecontainer", options: .caseInsensitive) != nil {
            return true
        }
        return false
    }

    @MainActor
    private func authenticateWithSpotify(url: URL) async throws -> URL {
        if Self.isRunningInLiveContainer {
            return try await SpotifyInAppWebAuthController(
                authURL: url,
                callbackScheme: Self.callbackScheme
            ).start()
        }
        do {
            let callbackURL = try await startWebAuthSession(url: url, scheme: Self.callbackScheme)
            WebAuthSessionHolder.shared.clear()
            return callbackURL
        } catch {
            WebAuthSessionHolder.shared.clear()
            if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                throw LastWaveError.unauthorized("Spotify sign-in was cancelled.")
            }
            return try await SpotifyInAppWebAuthController(
                authURL: url,
                callbackScheme: Self.callbackScheme
            ).start()
        }
    }

    @MainActor
    private func startWebAuthSession(url: URL, scheme: String) async throws -> URL {
        let provider = WebAuthPresentationProvider()
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: LastWaveError.unauthorized("Spotify sign-in returned no callback URL."))
                }
            }
            session.presentationContextProvider = provider
            session.prefersEphemeralWebBrowserSession = false
            WebAuthSessionHolder.shared.retain(session, provider: provider)
            session.start()
        }
    }
}
