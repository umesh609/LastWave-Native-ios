import Foundation

public actor YouTubeMusicSyncService: YouTubeMusicSyncProtocol {
    public static let shared = YouTubeMusicSyncService()

    private static let baseURL = "https://music.youtube.com/youtubei/v1"
    private static let origin = "https://music.youtube.com"
    private static let webRemixVersion = "1.20260707.12.00"
    private static let webApiKey = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
    private static let webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
    private static let maxPlaylistTrackFetches = 24
    private static let playlistFetchConcurrency = 4
    private static let cookieAttributeNames: Set<String> = [
        "path", "domain", "expires", "max-age", "samesite", "secure", "httponly", "priority", "partitioned"
    ]

    private struct PlaylistShell: Sendable {
        let id: String
        let title: String
        let artworkUrl: URL?
    }

    private let http: HTTPClient
    private let keychain: KeychainStore

    public init(http: HTTPClient = .shared, keychain: KeychainStore = .shared) {
        self.http = http
        self.keychain = keychain
    }

    // MARK: - Session

    public func storeSessionCookie(_ cookie: String, authUser: String = "0") async throws -> AuthAccount {
        let pairs = Self.cookiePairs(from: cookie)
        let normalized = Self.normalizedCookie(from: pairs)
        guard !normalized.isEmpty, !pairs.isEmpty else {
            throw LastWaveError.unauthorized("YouTube Music cookie cannot be empty.")
        }
        guard let sapisid = Self.cookieValue(named: "SAPISID", in: pairs)
            ?? Self.cookieValue(named: "__Secure-3PAPISID", in: pairs)
            ?? Self.cookieValue(named: "APISID", in: pairs)
            ?? Self.cookieValue(named: "__Secure-1PAPISID", in: pairs) else {
            throw LastWaveError.unauthorized("Cookie must contain SAPISID, __Secure-3PAPISID, or APISID.")
        }
        let trimmedUser = authUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAuthUser = trimmedUser.isEmpty ? "0" : trimmedUser

        try await keychain.setString(normalized, forKey: CredentialKeys.youtubeCookie)
        try await keychain.setString(resolvedAuthUser, forKey: CredentialKeys.youtubeAuthUser)
        try await keychain.setString(sapisid, forKey: CredentialKeys.youtubeSapisid)

        return AuthAccount(
            provider: .youtubeMusic,
            userId: "ytm:\(resolvedAuthUser)",
            displayName: "YouTube Music",
            isPremium: false
        )
    }

    /// Rehydrates the saved YouTube Music connection from Keychain after an app relaunch.
    public func restoreSavedAccount() async -> AuthAccount? {
        guard let cookie = await keychain.string(forKey: CredentialKeys.youtubeCookie), !cookie.isEmpty,
              let sapisid = await keychain.string(forKey: CredentialKeys.youtubeSapisid), !sapisid.isEmpty else {
            return nil
        }
        let authUser = (await keychain.string(forKey: CredentialKeys.youtubeAuthUser)) ?? "0"
        return AuthAccount(
            provider: .youtubeMusic,
            userId: "ytm:\(authUser.isEmpty ? "0" : authUser)",
            displayName: "YouTube Music",
            isPremium: false
        )
    }

    public func signOut() async {
        await keychain.removeValue(forKey: CredentialKeys.youtubeCookie)
        await keychain.removeValue(forKey: CredentialKeys.youtubeAuthUser)
        await keychain.removeValue(forKey: CredentialKeys.youtubeSapisid)
    }

    // MARK: - Library Sync

    public func syncLibraryAndHistory() async throws -> (liked: [PlayableTrack], playlists: [SyncedPlaylist], history: [PlayableTrack]) {
        var liked: [PlayableTrack] = []
        var history: [PlayableTrack] = []
        var playlists: [SyncedPlaylist] = []
        var succeeded = 0
        var firstError: Error?

        // Each section is independent: a single endpoint failing (e.g. history unavailable)
        // should not discard the sections that did load.
        do {
            liked = try await browseTracks(browseId: "VLLM")
            succeeded += 1
        } catch {
            firstError = firstError ?? error
        }
        do {
            history = try await browseTracks(browseId: "FEmusic_history")
            succeeded += 1
        } catch {
            firstError = firstError ?? error
        }
        do {
            playlists = try await browsePlaylists()
            succeeded += 1
        } catch {
            firstError = firstError ?? error
        }

        if succeeded == 0, let firstError {
            throw firstError
        }
        return (liked: liked, playlists: playlists, history: history)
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

    // MARK: - Private InnerTube Requests

    private func browseTracks(browseId: String) async throws -> [PlayableTrack] {
        let data = try await postAuthenticated(endpoint: "browse", body: [
            "context": clientContext(),
            "browseId": browseId
        ])
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LastWaveError.decodingFailure("YouTube Music returned an unreadable browse response.")
        }
        try ensureSignedIn(root)
        return extractTracks(from: root)
    }

    private func browsePlaylists() async throws -> [SyncedPlaylist] {
        let data = try await postAuthenticated(endpoint: "browse", body: [
            "context": clientContext(),
            "browseId": "FEmusic_liked_playlists"
        ])
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LastWaveError.decodingFailure("YouTube Music returned an unreadable playlists response.")
        }
        try ensureSignedIn(root)

        let shells = Array(collectPlaylistShells(in: root).prefix(Self.maxPlaylistTrackFetches))
        guard !shells.isEmpty else { return [] }

        var tracksByPlaylist: [String: [PlayableTrack]] = [:]
        var start = 0
        while start < shells.count {
            let end = min(start + Self.playlistFetchConcurrency, shells.count)
            let chunk = Array(shells[start..<end])
            await withTaskGroup(of: (String, [PlayableTrack]?).self) { group in
                for shell in chunk {
                    let playlistId = shell.id
                    group.addTask {
                        let browseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"
                        // nil means this playlist's track fetch failed: preserve any cached copy
                        // instead of overwriting it with an empty track list.
                        let tracks = try? await self.browseTracks(browseId: browseId)
                        return (playlistId, tracks)
                    }
                }
                for await (playlistId, tracks) in group {
                    if let tracks { tracksByPlaylist[playlistId] = tracks }
                }
            }
            start = end
        }

        let fetched = shells.compactMap { shell -> SyncedPlaylist? in
            guard let tracks = tracksByPlaylist[shell.id] else { return nil }
            return SyncedPlaylist(
                id: shell.id,
                provider: .youtubeMusic,
                title: shell.title,
                artworkUrl: shell.artworkUrl,
                trackCount: tracks.count,
                tracks: tracks
            )
        }
        if fetched.isEmpty {
            throw LastWaveError.notFound("YouTube Music could not load tracks for your playlists. Try syncing again.")
        }
        return fetched
    }

    private func postAuthenticated(endpoint: String, body: [String: Any]) async throws -> Data {
        guard let storedCookie = await keychain.string(forKey: CredentialKeys.youtubeCookie),
              let sapisid = await keychain.string(forKey: CredentialKeys.youtubeSapisid) else {
            throw LastWaveError.unauthorized("Sign in to YouTube Music first.")
        }
        let cookiePairs = Self.cookiePairs(from: storedCookie)
        let normalizedCookie = Self.normalizedCookie(from: cookiePairs)
        let cookieHeader = normalizedCookie.isEmpty ? storedCookie : normalizedCookie
        guard !cookieHeader.isEmpty else {
            throw LastWaveError.unauthorized("Sign in to YouTube Music first.")
        }
        let authUser = (await keychain.string(forKey: CredentialKeys.youtubeAuthUser)) ?? "0"
        guard var components = URLComponents(string: "\(Self.baseURL)/\(endpoint)") else {
            throw LastWaveError.invalidURL(endpoint)
        }
        components.queryItems = [
            URLQueryItem(name: "key", value: Self.webApiKey),
            URLQueryItem(name: "prettyPrint", value: "false")
        ]
        guard let url = components.url else {
            throw LastWaveError.invalidURL(endpoint)
        }
        let encoded = try JSONSerialization.data(withJSONObject: body)
        let headers: [String: String] = [
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Accept-Language": "en-US,en;q=0.9",
            "User-Agent": Self.webUA,
            "Origin": Self.origin,
            "Referer": "\(Self.origin)/",
            "X-Goog-Api-Format-Version": "1",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": Self.webRemixVersion,
            "Cookie": cookieHeader,
            "Authorization": CryptoHelpers.sapisidHashHeader(sapisid: sapisid, origin: Self.origin),
            "X-Goog-AuthUser": authUser,
            "X-Origin": Self.origin
        ]
        let resp = try await http.send(url: url, method: "POST", headers: headers, body: encoded)
        guard resp.isSuccess else {
            if resp.statusCode == 401 || resp.statusCode == 403 {
                throw LastWaveError.unauthorized("YouTube Music rejected the saved cookie (HTTP \(resp.statusCode)). Copy a fresh Cookie header from music.youtube.com and reconnect.")
            }
            throw LastWaveError.httpError(statusCode: resp.statusCode, message: "YouTube Music \(endpoint) failed")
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

    /// YouTube Music answers expired/missing cookies with HTTP 200 and a sign-in message.
    /// Inspect the `logged_in` tracking parameter so sync reports a real auth failure instead
    /// of silently returning empty libraries.
    private func ensureSignedIn(_ root: [String: Any]) throws {
        var sawLoggedInFlag = false
        if let context = root["responseContext"] as? [String: Any],
           let services = context["serviceTrackingParams"] as? [[String: Any]] {
            for service in services {
                guard let params = service["params"] as? [[String: Any]] else { continue }
                for param in params where (param["key"] as? String) == "logged_in" {
                    let rawValue = (param["value"] as? String) ?? (param["value"] as? NSNumber)?.stringValue
                    guard let rawValue else { continue }
                    sawLoggedInFlag = true
                    if rawValue != "1" {
                        throw LastWaveError.unauthorized("YouTube Music rejected the saved cookie. Copy a fresh Cookie header from music.youtube.com and reconnect.")
                    }
                }
            }
        }
        // Some InnerTube replies omit `logged_in` for anonymous requests and instead render a
        // sign-in message. Treat that as an auth failure so "empty" is never mistaken for synced.
        if !sawLoggedInFlag, containsSignInPrompt(root) {
            throw LastWaveError.unauthorized("YouTube Music rejected the saved cookie. Copy a fresh Cookie header from music.youtube.com and reconnect.")
        }
    }

    private func containsSignInPrompt(_ node: Any, depth: Int = 0) -> Bool {
        guard depth < 24 else { return false }
        if let dict = node as? [String: Any] {
            if dict["signInEndpoint"] != nil { return true }
            for child in dict.values where containsSignInPrompt(child, depth: depth + 1) {
                return true
            }
        } else if let arr = node as? [Any] {
            for el in arr where containsSignInPrompt(el, depth: depth + 1) {
                return true
            }
        }
        return false
    }

    // MARK: - Cookie Helpers

    private static func cookiePairs(from raw: String) -> [(name: String, value: String)] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("cookie:") {
            cleaned = String(cleaned.dropFirst("cookie:".count))
        }
        var pairs: [(name: String, value: String)] = []
        let separators = CharacterSet(charactersIn: ";\r\n")
        for part in cleaned.components(separatedBy: separators) {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let equalsIndex = trimmed.firstIndex(of: "=") else { continue }
            let name = trimmed[..<equalsIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !cookieAttributeNames.contains(name.lowercased()) else { continue }
            var value = trimmed[trimmed.index(after: equalsIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            guard !value.isEmpty else { continue }
            pairs.append((name: String(name), value: String(value)))
        }
        return pairs
    }

    private static func cookieValue(named name: String, in pairs: [(name: String, value: String)]) -> String? {
        let target = name.lowercased()
        return pairs.first { $0.name.lowercased() == target }?.value
    }

    private static func normalizedCookie(from pairs: [(name: String, value: String)]) -> String {
        pairs.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    // MARK: - Track Parsing

    private func extractTracks(from node: Any) -> [PlayableTrack] {
        var result: [PlayableTrack] = []
        var seen = Set<String>()
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                    if let parsed = parseResponsiveItem(item),
                       let vid = parsed.videoId, seen.insert(vid).inserted {
                        result.append(parsed)
                    }
                } else if let card = dict["musicTwoRowItemRenderer"] as? [String: Any] {
                    if let parsed = parseTwoRowItem(card),
                       let vid = parsed.videoId, seen.insert(vid).inserted {
                        result.append(parsed)
                    }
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
        guard let videoId = Self.videoId(from: item) else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        let title = Self.columnText(flex.first) ?? "Unknown Title"
        let meta = flex.count > 1 ? (Self.columnText(flex[1]) ?? "") : ""
        let parts = Self.splitMetadata(meta)
        let artist = parts.first ?? "Unknown Artist"
        let album = parts.count >= 3 ? parts[1] : nil
        let duration = Self.durationMs(in: parts) ?? Self.durationMs(fromColumns: flex)
        let thumb = Self.thumbnailURL(from: item["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: artist,
            album: album,
            artworkUrl: thumb,
            videoId: videoId,
            durationMs: duration
        )
    }

    private func parseTwoRowItem(_ card: [String: Any]) -> PlayableTrack? {
        guard let nav = card["navigationEndpoint"] as? [String: Any],
              let watch = nav["watchEndpoint"] as? [String: Any],
              let videoId = watch["videoId"] as? String,
              !videoId.isEmpty else { return nil }
        let title = Self.textRuns(card["title"]) ?? "Unknown Title"
        let subtitle = Self.textRuns(card["subtitle"]) ?? ""
        let parts = Self.splitMetadata(subtitle)
        let artist = parts.first ?? "Unknown Artist"
        let album = parts.count >= 3 ? parts[1] : nil
        let art = Self.thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
            ?? Self.thumbnailURL(from: card["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: artist,
            album: album,
            artworkUrl: art,
            videoId: videoId,
            durationMs: Self.durationMs(in: parts)
        )
    }

    private func collectPlaylistShells(in node: Any) -> [PlaylistShell] {
        var results: [PlaylistShell] = []
        var seen = Set<String>()
        func append(browseId: String, title: String, art: String?) {
            guard browseId.hasPrefix("VL") || browseId.hasPrefix("PL") else { return }
            guard seen.insert(browseId).inserted else { return }
            let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
            results.append(PlaylistShell(
                id: browseId,
                title: cleaned.isEmpty ? "Playlist" : cleaned,
                artworkUrl: art.flatMap(URL.init(string:))
            ))
        }
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let card = dict["musicTwoRowItemRenderer"] as? [String: Any],
                   let nav = card["navigationEndpoint"] as? [String: Any],
                   let browse = nav["browseEndpoint"] as? [String: Any],
                   let browseId = browse["browseId"] as? String {
                    let title = Self.textRuns(card["title"]) ?? "Playlist"
                    let art = Self.thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
                        ?? Self.thumbnailURL(from: card["thumbnail"] as? [String: Any])
                    append(browseId: browseId, title: title, art: art)
                }
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   Self.videoId(from: item) == nil,
                   let nav = item["navigationEndpoint"] as? [String: Any],
                   let browse = nav["browseEndpoint"] as? [String: Any],
                   let browseId = browse["browseId"] as? String {
                    let flex = item["flexColumns"] as? [[String: Any]] ?? []
                    let title = Self.columnText(flex.first) ?? "Playlist"
                    let art = Self.thumbnailURL(from: item["thumbnail"] as? [String: Any])
                    append(browseId: browseId, title: title, art: art)
                }
                for child in dict.values { walk(child) }
            } else if let arr = value as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(node)
        return results
    }

    private static func videoId(from item: [String: Any]) -> String? {
        if let vid = ((item["playlistItemData"] as? [String: Any])?["videoId"] as? String), !vid.isEmpty {
            return vid
        }
        if let nav = item["navigationEndpoint"] as? [String: Any] {
            if let watch = nav["watchEndpoint"] as? [String: Any],
               let vid = watch["videoId"] as? String, !vid.isEmpty {
                return vid
            }
            if let watch = nav["reelWatchEndpoint"] as? [String: Any],
               let vid = watch["videoId"] as? String, !vid.isEmpty {
                return vid
            }
        }
        return nil
    }

    private static func columnText(_ column: [String: Any]?) -> String? {
        guard let renderer = column?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] else {
            return nil
        }
        return textRuns(renderer["text"])
    }

    private static func textRuns(_ value: Any?) -> String? {
        guard let dict = value as? [String: Any] else { return nil }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        if let simple = dict["simpleText"] as? String {
            let trimmed = simple.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    private static func thumbnailURL(from container: [String: Any]?) -> String? {
        guard let container else { return nil }
        let renderer = (container["musicThumbnailRenderer"] as? [String: Any]) ?? container
        let thumbnail = renderer["thumbnail"] as? [String: Any]
        let thumbs = thumbnail?["thumbnails"] as? [[String: Any]]
        let raw = (thumbs?.last?["url"] as? String)
            ?? (thumbnail?["url"] as? String)
            ?? (container["url"] as? String)
        return normalizedArtworkURL(raw)
    }

    private static func normalizedArtworkURL(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.hasPrefix("/") {
            value = origin + value
        }
        if let range = value.range(of: "=w120-h120") {
            value = value.replacingCharacters(in: range, with: "=w544-h544")
        }
        return value
    }

    private static func splitMetadata(_ raw: String) -> [String] {
        let normalized = raw.replacingOccurrences(of: " · ", with: " • ")
        return normalized.components(separatedBy: " • ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func durationMs(in parts: [String]) -> Int64? {
        for part in parts.reversed() {
            if let ms = parseDurationMs(part) { return ms }
        }
        return nil
    }

    private static func durationMs(fromColumns flex: [[String: Any]]) -> Int64? {
        for column in flex.reversed() {
            if let text = columnText(column), let ms = parseDurationMs(text) {
                return ms
            }
        }
        return nil
    }

    private static func parseDurationMs(_ raw: String) -> Int64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard pieces.count == 2 || pieces.count == 3 else { return nil }
        var total: Int64 = 0
        for piece in pieces {
            guard let value = Int64(piece), value >= 0 else { return nil }
            total = total * 60 + value
        }
        guard total > 0 else { return nil }
        return total * 1000
    }
}
