import Foundation

public actor YouTubeMusicSyncService: YouTubeMusicSyncProtocol {
    public static let shared = YouTubeMusicSyncService()

    private static let baseURL = "https://music.youtube.com/youtubei/v1"
    private static let origin = "https://music.youtube.com"
    private static let webRemixVersion = "1.20260707.12.00"
    private static let webApiKey = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
    private static let webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
    private static let maxPlaylistTrackFetches = 120
    private static let maxBrowsePages = 60
    private static let maxHistoryPages = 15
    private static let maxPlaylistListPages = 15
    private static let playlistFetchConcurrency = 4
    private static let cookieAttributeNames: Set<String> = [
        "path", "domain", "expires", "max-age", "samesite", "secure", "httponly", "priority", "partitioned"
    ]
    private static let nonTrackTypes: Set<String> = [
        "artist", "album", "playlist", "podcast", "episode", "profile", "radio", "station"
    ]
    private static let mediaTypePrefixes: Set<String> = [
        "song", "video", "single", "ep", "album", "playlist", "podcast", "episode", "artist", "profile", "radio", "station", "audio"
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


    public func signInWithWebView(authUser: String = "0") async throws -> AuthAccount {
        #if canImport(UIKit)
        let cookieHeader = try await YouTubeMusicInAppWebAuthController.signIn()
        return try await storeSessionCookie(cookieHeader, authUser: authUser)
        #else
        throw LastWaveError.unauthorized("YouTube Music web sign-in is only supported on iOS.")
        #endif
    }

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


    public func syncLibraryAndHistory() async throws -> (liked: [PlayableTrack], playlists: [SyncedPlaylist], history: [PlayableTrack]) {
        var liked: [PlayableTrack] = []
        var history: [PlayableTrack] = []
        var playlists: [SyncedPlaylist] = []
        var succeeded = 0
        var firstError: Error?

        do {
            liked = try await browseTracks(browseId: "VLLM", maxPages: Self.maxBrowsePages)
            succeeded += 1
        } catch {
            firstError = firstError ?? error
        }
        do {
            history = try await browseTracks(browseId: "FEmusic_history", maxPages: Self.maxHistoryPages)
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
        let normalizedId = playlistId.hasPrefix("VL") ? String(playlistId.dropFirst(2)) : playlistId
        var start = 0
        while start < actions.count {
            let end = min(start + 100, actions.count)
            let chunk = Array(actions[start..<end])
            let body: [String: Any] = [
                "context": clientContext(),
                "playlistId": normalizedId,
                "actions": chunk
            ]
            _ = try await postAuthenticated(endpoint: "browse/edit_playlist", body: body)
            start = end
        }
    }


    private func browseTracks(browseId: String, maxPages: Int = maxBrowsePages) async throws -> [PlayableTrack] {
        var tracks: [PlayableTrack] = []
        var seenVideoIds = Set<String>()
        var seenTokens = Set<String>()
        var continuation: String?
        var page = 0

        while page < maxPages {
            let data: Data
            if let token = continuation {
                data = try await postAuthenticated(
                    endpoint: "browse",
                    body: ["context": clientContext(), "continuation": token],
                    extraQueryItems: [
                        URLQueryItem(name: "ctoken", value: token),
                        URLQueryItem(name: "continuation", value: token),
                        URLQueryItem(name: "type", value: "next")
                    ]
                )
            } else {
                data = try await postAuthenticated(endpoint: "browse", body: [
                    "context": clientContext(),
                    "browseId": browseId
                ])
            }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                if page == 0 {
                    throw LastWaveError.decodingFailure("YouTube Music returned an unreadable browse response.")
                }
                break
            }
            if page == 0 {
                try ensureSignedIn(root)
            }
            let pageTracks = extractTracks(from: root)
            var addedCount = 0
            for track in pageTracks {
                if let vid = track.videoId, seenVideoIds.insert(vid).inserted {
                    tracks.append(track)
                    addedCount += 1
                }
            }
            page += 1
            if page > 1 && addedCount == 0 { break }
            guard let nextToken = extractContinuationToken(from: root),
                  seenTokens.insert(nextToken).inserted else { break }
            continuation = nextToken
        }
        return tracks
    }

    private func browsePlaylists() async throws -> [SyncedPlaylist] {
        var shells: [PlaylistShell] = []
        var seenIds = Set<String>()
        var seenTokens = Set<String>()
        var continuation: String?
        var page = 0

        while page < Self.maxPlaylistListPages && shells.count < Self.maxPlaylistTrackFetches {
            let data: Data
            if let token = continuation {
                data = try await postAuthenticated(
                    endpoint: "browse",
                    body: ["context": clientContext(), "continuation": token],
                    extraQueryItems: [
                        URLQueryItem(name: "ctoken", value: token),
                        URLQueryItem(name: "continuation", value: token),
                        URLQueryItem(name: "type", value: "next")
                    ]
                )
            } else {
                data = try await postAuthenticated(endpoint: "browse", body: [
                    "context": clientContext(),
                    "browseId": "FEmusic_liked_playlists"
                ])
            }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                if page == 0 {
                    throw LastWaveError.decodingFailure("YouTube Music returned an unreadable playlists response.")
                }
                break
            }
            if page == 0 {
                try ensureSignedIn(root)
            }
            var addedCount = 0
            for shell in collectPlaylistShells(in: root) {
                let normalizedId = shell.id.hasPrefix("VL") ? shell.id : "VL\(shell.id)"
                if normalizedId == "VLLM" || normalizedId == "VLSE" { continue }
                if seenIds.insert(normalizedId).inserted {
                    shells.append(shell)
                    addedCount += 1
                    if shells.count >= Self.maxPlaylistTrackFetches { break }
                }
            }
            page += 1
            if page > 1 && addedCount == 0 { break }
            guard let nextToken = extractContinuationToken(from: root),
                  seenTokens.insert(nextToken).inserted else { break }
            continuation = nextToken
        }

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
                        let tracks = try? await self.browseTracks(browseId: browseId, maxPages: Self.maxBrowsePages)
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

    private func postAuthenticated(
        endpoint: String,
        body: [String: Any],
        extraQueryItems: [URLQueryItem] = []
    ) async throws -> Data {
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
        var items = [
            URLQueryItem(name: "key", value: Self.webApiKey),
            URLQueryItem(name: "prettyPrint", value: "false")
        ]
        items.append(contentsOf: extraQueryItems)
        components.queryItems = items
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


    private func extractContinuationToken(from node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let continuations = dict["continuations"] as? [[String: Any]] {
                for entry in continuations {
                    if let nextData = entry["nextContinuationData"] as? [String: Any],
                       let token = nextData["continuation"] as? String,
                       !token.isEmpty {
                        return token
                    }
                }
            }
            if let contItem = dict["continuationItemRenderer"] as? [String: Any],
               let endpoint = contItem["continuationEndpoint"] as? [String: Any],
               let command = endpoint["continuationCommand"] as? [String: Any],
               let token = command["token"] as? String,
               !token.isEmpty {
                return token
            }
            let preferredKeys = [
                "continuationContents", "musicPlaylistShelfContinuation", "musicShelfContinuation",
                "gridContinuation", "sectionListContinuation", "onResponseReceivedActions",
                "appendContinuationItemsAction", "continuationItems", "contents", "tabs",
                "tabRenderer", "content", "sectionListRenderer", "musicPlaylistShelfRenderer",
                "musicShelfRenderer", "gridRenderer", "items"
            ]
            for key in preferredKeys {
                if let child = dict[key], let token = extractContinuationToken(from: child) {
                    return token
                }
            }
            for key in dict.keys.sorted() where !preferredKeys.contains(key) {
                if let child = dict[key], let token = extractContinuationToken(from: child) {
                    return token
                }
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                if let token = extractContinuationToken(from: el) {
                    return token
                }
            }
        }
        return nil
    }

    private func extractTracks(from node: Any) -> [PlayableTrack] {
        var result: [PlayableTrack] = []
        var seen = Set<String>()

        func appendList(_ items: [[String: Any]]) {
            for entry in items {
                if let item = entry["musicResponsiveListItemRenderer"] as? [String: Any],
                   let parsed = parseResponsiveItem(item),
                   let vid = parsed.videoId,
                   seen.insert(vid).inserted {
                    result.append(parsed)
                } else if let card = entry["musicTwoRowItemRenderer"] as? [String: Any],
                          let parsed = parseTwoRowItem(card),
                          let vid = parsed.videoId,
                          seen.insert(vid).inserted {
                    result.append(parsed)
                }
            }
        }

        func walkContainers(_ value: Any) {
            if let dict = value as? [String: Any] {
                for key in [
                    "musicPlaylistShelfRenderer", "musicPlaylistShelfContinuation",
                    "musicShelfRenderer", "musicShelfContinuation"
                ] {
                    if let shelf = dict[key] as? [String: Any],
                       let contents = shelf["contents"] as? [[String: Any]] {
                        appendList(contents)
                        return
                    }
                }
                if let action = dict["appendContinuationItemsAction"] as? [String: Any],
                   let items = action["continuationItems"] as? [[String: Any]] {
                    appendList(items)
                    return
                }
                for key in dict.keys.sorted() {
                    if let child = dict[key] { walkContainers(child) }
                }
            } else if let arr = value as? [Any] {
                for el in arr { walkContainers(el) }
            }
        }

        walkContainers(node)
        if !result.isEmpty { return result }

        func walkFallback(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   let parsed = parseResponsiveItem(item),
                   let vid = parsed.videoId, seen.insert(vid).inserted {
                    result.append(parsed)
                } else if let card = dict["musicTwoRowItemRenderer"] as? [String: Any],
                          let parsed = parseTwoRowItem(card),
                          let vid = parsed.videoId, seen.insert(vid).inserted {
                    result.append(parsed)
                }
                for key in dict.keys.sorted() {
                    if let child = dict[key] { walkFallback(child) }
                }
            } else if let arr = value as? [Any] {
                for el in arr { walkFallback(el) }
            }
        }
        walkFallback(node)
        return result
    }

    private func parseTrackMetadata(_ parts: [String]) -> (artist: String, album: String?, durationMs: Int64?) {
        let duration = Self.durationMs(in: parts)
        var textParts: [String] = []
        for (index, rawPart) in parts.enumerated() {
            let trimmed = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let lower = trimmed.lowercased()
            if index == 0 && Self.mediaTypePrefixes.contains(lower) { continue }
            if Self.parseDurationMs(trimmed) != nil { continue }
            if Self.isStatsMetadataPart(lower) { continue }
            if trimmed.count == 4, let year = Int(trimmed), year >= 1900 && year <= 2100 { continue }
            textParts.append(trimmed)
        }
        let artist = textParts.first ?? "Unknown Artist"
        let album = textParts.count >= 2 ? textParts[1] : nil
        return (artist.isEmpty ? "Unknown Artist" : artist, album, duration)
    }

    private static func isStatsMetadataPart(_ lower: String) -> Bool {
        if lower.hasPrefix("monthly audience") || lower.hasPrefix("monthly listener") {
            return true
        }
        let suffixes = [" views", " view", " plays", " play", " likes", " like", " subscribers", " subscriber"]
        guard let firstScalar = lower.unicodeScalars.first, CharacterSet.decimalDigits.contains(firstScalar) else {
            return false
        }
        return suffixes.contains { lower.hasSuffix($0) }
    }

    private func parseResponsiveItem(_ item: [String: Any]) -> PlayableTrack? {
        guard let videoId = Self.videoId(from: item) else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        let title = Self.columnText(flex.first) ?? "Unknown Title"
        let meta = flex.count > 1 ? (Self.columnText(flex[1]) ?? "") : ""
        let parts = Self.splitMetadata(meta)
        if let first = parts.first?.lowercased(), Self.nonTrackTypes.contains(first) {
            return nil
        }
        let parsed = parseTrackMetadata(parts)
        let duration = parsed.durationMs ?? Self.durationMs(fromColumns: flex)
        let thumb = Self.thumbnailURL(from: item["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: parsed.artist,
            album: parsed.album,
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
        if let first = parts.first?.lowercased(), Self.nonTrackTypes.contains(first) {
            return nil
        }
        let parsed = parseTrackMetadata(parts)
        let art = Self.thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
            ?? Self.thumbnailURL(from: card["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: parsed.artist,
            album: parsed.album,
            artworkUrl: art,
            videoId: videoId,
            durationMs: parsed.durationMs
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
