import Foundation

public actor YouTubeMusicSyncService: YouTubeMusicSyncProtocol {
    public static let shared = YouTubeMusicSyncService()

    private static let baseURL = "https://music.youtube.com/youtubei/v1"
    private static let origin = "https://music.youtube.com"
    private static let webRemixVersion = "1.20250421.01.00"
    private static let webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36"

    private let http: HTTPClient
    private let keychain: KeychainStore

    public init(http: HTTPClient = .shared, keychain: KeychainStore = .shared) {
        self.http = http
        self.keychain = keychain
    }

    public func storeSessionCookie(_ cookie: String, authUser: String = "0") async throws -> AuthAccount {
        let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LastWaveError.unauthorized("YouTube Music cookie cannot be empty.")
        }
        guard let sapisid = extractCookieValue(name: "SAPISID", from: trimmed)
            ?? extractCookieValue(name: "__Secure-3PAPISID", from: trimmed)
            ?? extractCookieValue(name: "APISID", from: trimmed) else {
            throw LastWaveError.unauthorized("Cookie must contain SAPISID, __Secure-3PAPISID, or APISID.")
        }

        try await keychain.setString(trimmed, forKey: CredentialKeys.youtubeCookie)
        try await keychain.setString(authUser, forKey: CredentialKeys.youtubeAuthUser)
        try await keychain.setString(sapisid, forKey: CredentialKeys.youtubeSapisid)

        return AuthAccount(
            provider: .youtubeMusic,
            userId: "ytm:\(authUser)",
            displayName: "YouTube Music",
            isPremium: false
        )
    }

    public func syncLibraryAndHistory() async throws -> (liked: [PlayableTrack], playlists: [SyncedPlaylist], history: [PlayableTrack]) {
        async let liked = browseTracks(browseId: "VLLM")
        async let history = browseTracks(browseId: "FEmusic_history")
        async let playlists = browsePlaylists()
        return try await (liked, playlists, history)
    }

    public func setTrackLiked(videoId: String, liked: Bool) async throws {
        let endpoint = liked ? "like/like" : "like/removelike"
        let body: [String: Any] = [
            "context": clientContext(),
            "target": ["videoId": videoId]
        ]
        _ = try await postAuthenticated(endpoint: endpoint, body: body)
    }

    public func pushPlaylistTracks(playlistId: String, tracks: [PlayableTrack]) async throws {
        let actions: [[String: Any]] = tracks.compactMap(\.videoId).map { vid in
            ["action": "ACTION_ADD_VIDEO", "addedVideoId": vid, "dedupeOption": "DEDUPE_OPTION_SKIP"]
        }
        guard !actions.isEmpty else { return }
        let body: [String: Any] = [
            "context": clientContext(),
            "playlistId": playlistId.replacingOccurrences(of: "VL", with: ""),
            "actions": actions
        ]
        _ = try await postAuthenticated(endpoint: "browse/edit_playlist", body: body)
    }

    public func signOut() async {
        await keychain.removeValue(forKey: CredentialKeys.youtubeCookie)
        await keychain.removeValue(forKey: CredentialKeys.youtubeAuthUser)
        await keychain.removeValue(forKey: CredentialKeys.youtubeSapisid)
    }

    // MARK: - Private InnerTube Requests

    private func browseTracks(browseId: String) async throws -> [PlayableTrack] {
        let data = try await postAuthenticated(endpoint: "browse", body: [
            "context": clientContext(),
            "browseId": browseId
        ])
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return extractTracksRecursively(from: root)
    }

    private func browsePlaylists() async throws -> [SyncedPlaylist] {
        let data = try await postAuthenticated(endpoint: "browse", body: [
            "context": clientContext(),
            "browseId": "FEmusic_liked_playlists"
        ])
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var found: [SyncedPlaylist] = []
        collectPlaylists(in: root, out: &found)
        return found
    }

    private func postAuthenticated(endpoint: String, body: [String: Any]) async throws -> Data {
        guard let cookie = await keychain.string(forKey: CredentialKeys.youtubeCookie),
              let sapisid = await keychain.string(forKey: CredentialKeys.youtubeSapisid) else {
            throw LastWaveError.unauthorized("Sign in to YouTube Music first.")
        }
        let authUser = (await keychain.string(forKey: CredentialKeys.youtubeAuthUser)) ?? "0"
        guard let url = URL(string: "\(Self.baseURL)/\(endpoint)?prettyPrint=false") else {
            throw LastWaveError.invalidURL(endpoint)
        }
        let encoded = try JSONSerialization.data(withJSONObject: body)
        let headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": Self.webUA,
            "Origin": Self.origin,
            "Referer": "\(Self.origin)/",
            "X-Goog-Api-Format-Version": "1",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": Self.webRemixVersion,
            "Cookie": cookie,
            "Authorization": CryptoHelpers.sapisidHashHeader(sapisid: sapisid, origin: Self.origin),
            "X-Goog-AuthUser": authUser,
            "X-Origin": Self.origin
        ]
        let resp = try await http.send(url: url, method: "POST", headers: headers, body: encoded)
        guard resp.isSuccess else {
            throw LastWaveError.httpError(statusCode: resp.statusCode, message: "YTM \(endpoint) failed")
        }
        return resp.data
    }

    private func clientContext() -> [String: Any] {
        [
            "client": [
                "clientName": "WEB_REMIX",
                "clientVersion": Self.webRemixVersion,
                "hl": "en",
                "gl": "US"
            ]
        ]
    }

    private func extractCookieValue(name: String, from cookieHeader: String) -> String? {
        for part in cookieHeader.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("\(name)=") {
                return String(trimmed.dropFirst(name.count + 1))
            }
        }
        return nil
    }

    private func extractTracksRecursively(from node: Any) -> [PlayableTrack] {
        var result: [PlayableTrack] = []
        var seen = Set<String>()
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   let parsed = parseResponsiveItem(item),
                   let vid = parsed.videoId, seen.insert(vid).inserted {
                    result.append(parsed)
                }
                for child in dict.values { walk(child) }
            } else if let arr = value as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(node)
        return result
    }

    private func parseResponsiveItem(_ item: [String: Any]) -> PlayableTrack? {
        guard let playlistItemData = item["playlistItemData"] as? [String: Any],
              let videoId = playlistItemData["videoId"] as? String else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        let title = firstRunText(in: flex.first) ?? "Unknown Title"
        let artist = flex.count > 1 ? (firstRunText(in: flex[1]) ?? "Unknown Artist") : "Unknown Artist"
        let thumb = ((item["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])
            .flatMap { ($0["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] }?
            .last?["url"] as? String
        return PlayableTrack(title: title, artist: artist, artworkUrl: thumb, videoId: videoId)
    }

    private func collectPlaylists(in node: Any, out: inout [SyncedPlaylist]) {
        if let dict = node as? [String: Any] {
            if let card = dict["musicTwoRowItemRenderer"] as? [String: Any],
               let nav = card["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               browseId.hasPrefix("VL") || browseId.hasPrefix("PL") {
                let title = ((card["title"] as? [String: Any])?["runs"] as? [[String: Any]])?.first?["text"] as? String ?? "Playlist"
                let art = ((card["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])
                    .flatMap { ($0["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] }?
                    .last?["url"] as? String
                out.append(SyncedPlaylist(
                    id: browseId,
                    provider: .youtubeMusic,
                    title: title,
                    artworkUrl: art.flatMap(URL.init(string:)),
                    trackCount: 0,
                    tracks: []
                ))
            }
            for child in dict.values { collectPlaylists(in: child, out: &out) }
        } else if let arr = node as? [Any] {
            for el in arr { collectPlaylists(in: el, out: &out) }
        }
    }

    private func firstRunText(in column: [String: Any]?) -> String? {
        let renderer = column?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
        let runs = (renderer?["text"] as? [String: Any])?["runs"] as? [[String: Any]]
        return runs?.first?["text"] as? String
    }
}
