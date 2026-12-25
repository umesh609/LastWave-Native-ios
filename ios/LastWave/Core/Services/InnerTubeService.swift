import Foundation

/// InnerTube / Limusic API client aligned with `LastWave-Native` `InnerTubeMusicApi.kt` & `InnerTubeMusicModels.kt`:
/// - Probes `VISIONOS` → `VISIONOS 1.02` → `ANDROID_VR` → `IOS` → `ANDROID` audio profiles with
///   `WEB_REMIX` fallbacks for search, browse and authenticated requests
/// - Strips web `Origin`/`Referer` on stream requests minted by the app clients
/// - Flags streams with `isChunkedRangeRequired = true` (<= 512 KB range chunks)
public actor InnerTubeService: InnerTubeServiceProtocol {
    public static let shared = InnerTubeService()

    private struct ClientProfile: Sendable {
        let name: String
        let clientIdHeader: String
        let version: String
        let userAgent: String
        let useMusicPlayerEndpoint: Bool
        let stripsMediaHeaders: Bool
        let extraClientFields: [String: String]
        let androidSdkVersion: Int?
    }

    private struct PlaylistCard: Sendable {
        let browseId: String
        let title: String
    }

    private struct MoodTile: Sendable {
        let title: String
        let browseId: String
        let params: String?
    }

    private static let maxHomePlaylistResolutions = 4
    private static let maxMoodResolutions = 6
    private static let maxTracksPerSection = 25
    private static let preferredMoodNames = [
        "chill", "focus", "workout", "feel good", "party", "sleep", "romance", "commute"
    ]

    private static let musicBaseURL = "https://music.youtube.com/youtubei/v1"
    private static let youtubeBaseURL = "https://www.youtube.com/youtubei/v1"
    private static let fallbackWebKey = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"
    private static let fallbackWebVersion = "1.20260707.12.00"
    private static let visionOSApiKey = "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"

    private static let webRemixProfile = ClientProfile(
        name: "WEB_REMIX",
        clientIdHeader: "67",
        version: fallbackWebVersion,
        userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0",
        useMusicPlayerEndpoint: true,
        stripsMediaHeaders: false,
        extraClientFields: [:],
        androidSdkVersion: nil
    )

    private static let audioClientCatalog: [ClientProfile] = [
        ClientProfile(
            name: "VISIONOS",
            clientIdHeader: "101",
            version: "0.1",
            userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15",
            useMusicPlayerEndpoint: true,
            stripsMediaHeaders: true,
            extraClientFields: [
                "osName": "VISION_OS",
                "osVersion": "1.3",
                "deviceMake": "Apple",
                "deviceModel": "RealityDevice14,1",
                "platform": "MOBILE"
            ],
            androidSdkVersion: nil
        ),
        ClientProfile(
            name: "VISIONOS",
            clientIdHeader: "101",
            version: "1.02",
            userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
            useMusicPlayerEndpoint: true,
            stripsMediaHeaders: true,
            extraClientFields: [
                "osName": "visionOS",
                "osVersion": "26.5.23O471",
                "deviceMake": "Apple",
                "deviceModel": "RealityDevice17,1"
            ],
            androidSdkVersion: nil
        ),
        ClientProfile(
            name: "ANDROID_VR",
            clientIdHeader: "28",
            version: "1.65.10",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            useMusicPlayerEndpoint: true,
            stripsMediaHeaders: true,
            extraClientFields: [:],
            androidSdkVersion: 32
        ),
        ClientProfile(
            name: "IOS",
            clientIdHeader: "5",
            version: "20.10.4",
            userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            useMusicPlayerEndpoint: true,
            stripsMediaHeaders: true,
            extraClientFields: [
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone OS",
                "osVersion": "18.3.2.22D82"
            ],
            androidSdkVersion: nil
        ),
        ClientProfile(
            name: "ANDROID",
            clientIdHeader: "3",
            version: "20.10.38",
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip",
            useMusicPlayerEndpoint: true,
            stripsMediaHeaders: true,
            extraClientFields: [:],
            androidSdkVersion: 30
        )
    ]

    private let http: HTTPClient
    private let keychain: KeychainStore
    private var visitorData: String?

    public init(http: HTTPClient = .shared, keychain: KeychainStore = .shared) {
        self.http = http
        self.keychain = keychain
    }

    public func search(query: String) async throws -> [PlayableTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let body: [String: Any] = [
            "context": makeContext(for: Self.webRemixProfile),
            "query": trimmed,
            "params": "EgWKAQIIAWoKEAMQBBAJEAoQBQ=="
        ]
        let data = try await post(
            base: Self.musicBaseURL,
            endpoint: "search",
            body: body,
            profile: Self.webRemixProfile,
            apiKey: Self.fallbackWebKey,
            allowAnonymousRetry: true
        )
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        captureVisitorData(from: root)
        return extractTracksRecursively(from: root)
    }

    public func fetchQuickPicks() async throws -> [BrowseSection] {
        // Fetch Home and Explore concurrently. Signed-out `FEmusic_home` currently returns
        // playlist cards (`browseEndpoint`) with zero direct `watchEndpoint` items, while
        // `FEmusic_explore` returns directly playable `Trending` and `New music videos` shelves.
        async let homeFetch = fetchBrowseResult(browseId: "FEmusic_home")
        async let exploreFetch = fetchBrowseResult(browseId: "FEmusic_explore")

        var sections: [BrowseSection] = []
        var seenTitles = Set<String>()
        var firstError: Error?

        func appendUnique(_ incoming: [BrowseSection]) {
            for section in incoming where !section.items.isEmpty {
                let key = section.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if seenTitles.insert(key).inserted {
                    sections.append(section)
                }
            }
        }

        var homeRoot: [String: Any]?
        switch await homeFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                homeRoot = root
                var directHome: [BrowseSection] = []
                collectShelves(in: root, out: &directHome)
                appendUnique(directHome)
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            firstError = error
        }

        var exploreRoot: [String: Any]?
        switch await exploreFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                exploreRoot = root
                var exploreShelves: [BrowseSection] = []
                collectShelves(in: root, out: &exploreShelves)
                appendUnique(exploreShelves)
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            if firstError == nil { firstError = error }
        }

        if let homeRoot {
            let cards = extractPlaylistCards(from: homeRoot)
            if sections.count < 3, !cards.isEmpty {
                let resolved = await resolvePlaylistSections(
                    Array(cards.prefix(Self.maxHomePlaylistResolutions)),
                    idPrefix: "home-pl"
                )
                appendUnique(resolved)
            }
        }

        if sections.isEmpty {
            switch await fetchBrowseResult(browseId: "FEmusic_charts") {
            case .success(let data):
                if let chartsRoot = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    captureVisitorData(from: chartsRoot)
                    var chartShelves: [BrowseSection] = []
                    collectShelves(in: chartsRoot, out: &chartShelves)
                    appendUnique(chartShelves)
                }
            case .failure(let error):
                if isCancellation(error) { throw error }
                if firstError == nil { firstError = error }
            }
        }

        if sections.isEmpty, let exploreRoot {
            let fallbackCards = extractPlaylistCards(from: exploreRoot)
            if !fallbackCards.isEmpty {
                let resolved = await resolvePlaylistSections(
                    Array(fallbackCards.prefix(Self.maxHomePlaylistResolutions)),
                    idPrefix: "explore-pl"
                )
                appendUnique(resolved)
            }
        }

        if sections.isEmpty, let firstError {
            throw firstError
        }
        return sections
    }

    public func fetchMoodRadios() async throws -> [BrowseSection] {
        let root = try await fetchBrowseRoot(browseId: "FEmusic_moods_and_genres", allowAnonymousRetry: true)

        var directShelves: [BrowseSection] = []
        collectShelves(in: root, out: &directShelves)
        if !directShelves.isEmpty {
            return directShelves
        }

        // Live `FEmusic_moods_and_genres` returns `gridRenderer` tiles backed by
        // `musicNavigationButtonRenderer` (`browseId` + `params`), not track shelves.
        let tiles = selectFeaturedMoods(extractMoodTiles(from: root), limit: Self.maxMoodResolutions)
        guard !tiles.isEmpty else { return [] }

        return await withTaskGroup(of: BrowseSection?.self) { group in
            for (index, tile) in tiles.enumerated() {
                group.addTask {
                    await self.resolveMoodSection(tile: tile, orderIndex: index)
                }
            }
            var collected: [BrowseSection] = []
            for await section in group {
                if let section, !section.items.isEmpty {
                    collected.append(section)
                }
            }
            let rank = Dictionary(uniqueKeysWithValues: tiles.enumerated().map { ($1.title.lowercased(), $0) })
            return collected.sorted {
                (rank[$0.title.lowercased()] ?? Int.max) < (rank[$1.title.lowercased()] ?? Int.max)
            }
        }
    }

    public func resolveStream(videoId: String) async throws -> ResolvedAudioStream {
        guard !videoId.isEmpty else {
            throw LastWaveError.notFound("Missing videoId for stream resolution.")
        }

        var lastError: Error?
        var informativeError: Error?
        for profile in Self.audioClientCatalog {
            do {
                if let stream = try await resolveWithProfile(videoId: videoId, profile: profile) {
                    return stream
                }
            } catch {
                if isCancellation(error) { throw error }
                lastError = error
                // Prefer a concrete playability/format reason over a transport error from a later profile.
                if informativeError == nil, case LastWaveError.notFound = error {
                    informativeError = error
                }
            }
        }
        if let informativeError { throw informativeError }
        if let lastError { throw lastError }
        throw LastWaveError.notFound("No playable audio format found for \(videoId).")
    }

    // MARK: - Helpers

    private func fetchBrowseResult(browseId: String, params: String? = nil) async -> Result<Data, Error> {
        var body: [String: Any] = [
            "context": makeContext(for: Self.webRemixProfile),
            "browseId": browseId
        ]
        if let params, !params.isEmpty {
            body["params"] = params
        }
        do {
            let data = try await post(
                base: Self.musicBaseURL,
                endpoint: "browse",
                body: body,
                profile: Self.webRemixProfile,
                apiKey: Self.fallbackWebKey,
                allowAnonymousRetry: true
            )
            return .success(data)
        } catch {
            return .failure(error)
        }
    }

    private func fetchBrowseRoot(
        browseId: String,
        params: String? = nil,
        allowAnonymousRetry: Bool
    ) async throws -> [String: Any] {
        var body: [String: Any] = [
            "context": makeContext(for: Self.webRemixProfile),
            "browseId": browseId
        ]
        if let params, !params.isEmpty {
            body["params"] = params
        }
        let data = try await post(
            base: Self.musicBaseURL,
            endpoint: "browse",
            body: body,
            profile: Self.webRemixProfile,
            apiKey: Self.fallbackWebKey,
            allowAnonymousRetry: allowAnonymousRetry
        )
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LastWaveError.decodingFailure("InnerTube browse returned unreadable data.")
        }
        captureVisitorData(from: root)
        return root
    }

    private func resolvePlaylistSections(_ cards: [PlaylistCard], idPrefix: String) async -> [BrowseSection] {
        await withTaskGroup(of: BrowseSection?.self) { group in
            for (index, card) in cards.enumerated() {
                group.addTask {
                    await self.resolvePlaylistSection(card: card, idPrefix: idPrefix, orderIndex: index)
                }
            }
            var sections: [BrowseSection] = []
            for await section in group {
                if let section, !section.items.isEmpty {
                    sections.append(section)
                }
            }
            let rank = Dictionary(uniqueKeysWithValues: cards.enumerated().map { ($1.browseId, $0) })
            return sections.sorted { lhs, rhs in
                let lId = lhs.id.replacingOccurrences(of: "\(idPrefix)-", with: "")
                let rId = rhs.id.replacingOccurrences(of: "\(idPrefix)-", with: "")
                return (rank[lId] ?? Int.max) < (rank[rId] ?? Int.max)
            }
        }
    }

    private func resolvePlaylistSection(card: PlaylistCard, idPrefix: String, orderIndex: Int) async -> BrowseSection? {
        let browseId = card.browseId.hasPrefix("VL") ? card.browseId : "VL\(card.browseId)"
        guard let root = try? await fetchBrowseRoot(browseId: browseId, allowAnonymousRetry: true) else {
            return nil
        }
        let tracks = Array(extractTracksRecursively(from: root).prefix(Self.maxTracksPerSection))
        guard !tracks.isEmpty else { return nil }
        return BrowseSection(
            id: "\(idPrefix)-\(card.browseId)",
            title: card.title.isEmpty ? "Mix \(orderIndex + 1)" : card.title,
            items: tracks
        )
    }

    private func resolveMoodSection(tile: MoodTile, orderIndex: Int) async -> BrowseSection? {
        guard let categoryRoot = try? await fetchBrowseRoot(
            browseId: tile.browseId,
            params: tile.params,
            allowAnonymousRetry: true
        ) else {
            return nil
        }
        let directTracks = Array(extractTracksRecursively(from: categoryRoot).prefix(Self.maxTracksPerSection))
        if !directTracks.isEmpty {
            return BrowseSection(
                id: "mood-\(tile.params ?? "\(orderIndex)")",
                title: tile.title,
                items: directTracks
            )
        }
        guard let firstCard = extractPlaylistCards(from: categoryRoot).first else {
            return nil
        }
        let browseId = firstCard.browseId.hasPrefix("VL") ? firstCard.browseId : "VL\(firstCard.browseId)"
        guard let playlistRoot = try? await fetchBrowseRoot(browseId: browseId, allowAnonymousRetry: true) else {
            return nil
        }
        let tracks = Array(extractTracksRecursively(from: playlistRoot).prefix(Self.maxTracksPerSection))
        guard !tracks.isEmpty else { return nil }
        return BrowseSection(
            id: "mood-\(tile.params ?? "\(orderIndex)")",
            title: tile.title,
            items: tracks
        )
    }

    private func resolveWithProfile(videoId: String, profile: ClientProfile) async throws -> ResolvedAudioStream? {
        let base = profile.useMusicPlayerEndpoint ? Self.musicBaseURL : Self.youtubeBaseURL
        let key = profile.name == "VISIONOS" ? Self.visionOSApiKey : Self.fallbackWebKey
        let body: [String: Any] = [
            "context": makeContext(for: profile),
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        let data = try await post(base: base, endpoint: "player", body: body, profile: profile, apiKey: key)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LastWaveError.decodingFailure("InnerTube player returned unreadable data.")
        }
        if let playability = root["playabilityStatus"] as? [String: Any],
           let status = playability["status"] as? String,
           status != "OK" {
            let reason = (playability["reason"] as? String) ?? status
            throw LastWaveError.notFound("YouTube Music could not play this track: \(reason)")
        }
        guard let streaming = root["streamingData"] as? [String: Any] else {
            throw LastWaveError.notFound("YouTube Music returned no streaming data for this track.")
        }

        let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] ?? []
        let progressive = streaming["formats"] as? [[String: Any]] ?? []
        let audioFormats = (adaptive + progressive).compactMap { fmt -> (format: [String: Any], url: URL)? in
            let mime = (fmt["mimeType"] as? String ?? "").lowercased()
            guard mime.hasPrefix("audio/"), let url = directURL(from: fmt) else { return nil }
            return (fmt, url)
        }
        guard let best = audioFormats.max(by: { formatScore($0.format) < formatScore($1.format) }) else {
            throw LastWaveError.notFound("YouTube Music returned no playable audio formats for this track.")
        }

        let format = best.format
        let url = best.url
        let mime = (format["mimeType"] as? String) ?? "audio/mp4"
        let bitrateBps = (format["bitrate"] as? NSNumber)?.intValue ?? 128_000
        let sampleRate = (format["audioSampleRate"] as? String).flatMap(Double.init)
            ?? (format["audioSampleRate"] as? NSNumber)?.doubleValue
        let audioConfig = (root["playerConfig"] as? [String: Any])?["audioConfig"] as? [String: Any]
        let loudness = (audioConfig?["loudnessDb"] as? NSNumber)?.doubleValue
        let expiresIn = (streaming["expiresInSeconds"] as? NSNumber)?.doubleValue
            ?? (streaming["expiresInSeconds"] as? String).flatMap(Double.init)
            ?? 18_000

        var streamHeaders: [String: String] = ["User-Agent": profile.userAgent]
        if !profile.stripsMediaHeaders {
            streamHeaders["Origin"] = "https://music.youtube.com"
            streamHeaders["Referer"] = "https://music.youtube.com/"
        }

        return ResolvedAudioStream(
            url: url,
            mimeType: mime.components(separatedBy: ";").first ?? "audio/mp4",
            codec: mime.contains("mp4a") ? "aac" : (mime.contains("opus") ? "opus" : "audio"),
            bitrateKbps: bitrateBps / 1000,
            bitDepth: nil,
            sampleRateHz: sampleRate,
            qualityTier: .youtube,
            headers: streamHeaders,
            sourceName: "YouTube Music (\(profile.name))",
            isLossless: false,
            isDolbyAtmos: false,
            loudnessDb: loudness,
            expiresAt: Date().addingTimeInterval(expiresIn),
            isChunkedRangeRequired: true
        )
    }

    /// Prefers the direct `url`, falling back to the `url` query value inside `signatureCipher`/`cipher`.
    private func directURL(from format: [String: Any]) -> URL? {
        if let raw = format["url"] as? String, let url = URL(string: raw) { return url }
        guard let cipherRaw = (format["signatureCipher"] as? String) ?? (format["cipher"] as? String),
              let components = URLComponents(string: "https://placeholder.local/?\(cipherRaw)"),
              let rawURL = components.queryItems?.first(where: { $0.name == "url" })?.value else {
            return nil
        }
        return URL(string: rawURL)
    }

    private func formatScore(_ fmt: [String: Any]) -> Int {
        let mime = (fmt["mimeType"] as? String ?? "").lowercased()
        let itag = (fmt["itag"] as? Int) ?? (fmt["itag"] as? NSNumber)?.intValue ?? 0
        let bitrate = (fmt["bitrate"] as? Int) ?? (fmt["bitrate"] as? NSNumber)?.intValue ?? 0
        var score = bitrate / 1000
        if mime.contains("mp4a") || mime.contains("audio/mp4") { score += 1000 }
        if itag == 141 { score += 400 }
        if itag == 140 { score += 300 }
        if itag == 251 { score += 150 }
        return score
    }

    private func post(
        base: String,
        endpoint: String,
        body: [String: Any],
        profile: ClientProfile,
        apiKey: String,
        includeAuth: Bool = true,
        allowAnonymousRetry: Bool = false
    ) async throws -> Data {
        guard let url = URL(string: "\(base)/\(endpoint)?key=\(apiKey)&prettyPrint=false") else {
            throw LastWaveError.invalidURL(endpoint)
        }
        var headers: [String: String] = [
            "Content-Type": "application/json",
            "User-Agent": profile.userAgent,
            "Origin": "https://music.youtube.com",
            "X-Origin": "https://music.youtube.com",
            "Referer": "https://music.youtube.com/",
            "X-Goog-Api-Format-Version": "1",
            "X-YouTube-Client-Name": profile.clientIdHeader,
            "X-YouTube-Client-Version": profile.version,
            "Accept-Language": "en-US,en;q=0.9"
        ]
        if let visitorData, !visitorData.isEmpty {
            headers["X-Goog-Visitor-Id"] = visitorData
        }
        var sentAuth = false
        if includeAuth,
           let cookie = await keychain.string(forKey: CredentialKeys.youtubeCookie),
           !cookie.isEmpty,
           let sapisid = await keychain.string(forKey: CredentialKeys.youtubeSapisid),
           !sapisid.isEmpty,
           profile.name == "WEB_REMIX" {
            headers["Cookie"] = cookie
            headers["Authorization"] = CryptoHelpers.sapisidHashHeader(sapisid: sapisid)
            headers["X-Goog-AuthUser"] = (await keychain.string(forKey: CredentialKeys.youtubeAuthUser)) ?? "0"
            sentAuth = true
        }
        let encoded = try JSONSerialization.data(withJSONObject: body)
        let resp = try await http.send(url: url, method: "POST", headers: headers, body: encoded)
        guard resp.isSuccess else {
            if sentAuth, allowAnonymousRetry, (resp.statusCode == 401 || resp.statusCode == 403) {
                return try await post(
                    base: base,
                    endpoint: endpoint,
                    body: body,
                    profile: profile,
                    apiKey: apiKey,
                    includeAuth: false,
                    allowAnonymousRetry: false
                )
            }
            throw LastWaveError.httpError(statusCode: resp.statusCode, message: "InnerTube \(endpoint) HTTP \(resp.statusCode)")
        }
        return resp.data
    }

    private func makeContext(for profile: ClientProfile) -> [String: Any] {
        var client: [String: Any] = [
            "clientName": profile.name,
            "clientVersion": profile.version,
            "hl": "en",
            "gl": "US"
        ]
        if let visitorData, !visitorData.isEmpty {
            client["visitorData"] = visitorData
        }
        for (k, v) in profile.extraClientFields {
            client[k] = v
        }
        if let sdk = profile.androidSdkVersion {
            client["androidSdkVersion"] = sdk
        }
        return ["client": client]
    }

    private func captureVisitorData(from root: [String: Any]) {
        guard visitorData == nil,
              let ctx = root["responseContext"] as? [String: Any],
              let value = ctx["visitorData"] as? String,
              !value.isEmpty else { return }
        visitorData = value
    }

    private func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if case LastWaveError.cancelled = error { return true }
        if (error as? URLError)?.code == .cancelled { return true }
        return false
    }

    private func collectShelves(in node: Any, out: inout [BrowseSection]) {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicCarouselShelfRenderer"] as? [String: Any] {
                let header = shelf["header"] as? [String: Any]
                let title = textRuns((header?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any])?["title"])
                    ?? "Section"
                let items = extractTracksRecursively(from: shelf["contents"] ?? [])
                if !items.isEmpty {
                    out.append(BrowseSection(id: "\(title)-\(out.count)", title: title, items: items))
                }
            }
            if let shelf = dict["musicShelfRenderer"] as? [String: Any] {
                let title = textRuns(shelf["title"]) ?? "Section"
                let items = extractTracksRecursively(from: shelf["contents"] ?? [])
                if !items.isEmpty {
                    out.append(BrowseSection(id: "\(title)-\(out.count)", title: title, items: items))
                }
            }
            if let shelf = dict["musicPlaylistShelfRenderer"] as? [String: Any] {
                let title = textRuns(shelf["title"]) ?? "Playlist"
                let items = extractTracksRecursively(from: shelf["contents"] ?? [])
                if !items.isEmpty {
                    out.append(BrowseSection(id: "\(title)-\(out.count)", title: title, items: items))
                }
            }
            for child in dict.values { collectShelves(in: child, out: &out) }
        } else if let arr = node as? [Any] {
            for el in arr { collectShelves(in: el, out: &out) }
        }
    }

    private func extractPlaylistCards(from node: Any) -> [PlaylistCard] {
        var cards: [PlaylistCard] = []
        var seen = Set<String>()
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let card = dict["musicTwoRowItemRenderer"] as? [String: Any],
                   let nav = card["navigationEndpoint"] as? [String: Any],
                   let browse = nav["browseEndpoint"] as? [String: Any],
                   let browseId = browse["browseId"] as? String,
                   (browseId.hasPrefix("VL") || browseId.hasPrefix("PL")),
                   seen.insert(browseId).inserted {
                    let title = textRuns(card["title"]) ?? ""
                    cards.append(PlaylistCard(browseId: browseId, title: title))
                }
                for child in dict.values { walk(child) }
            } else if let arr = value as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(node)
        return cards
    }

    private func extractMoodTiles(from node: Any) -> [MoodTile] {
        var tiles: [MoodTile] = []
        var seen = Set<String>()
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let btn = dict["musicNavigationButtonRenderer"] as? [String: Any],
                   let title = textRuns(btn["buttonText"]),
                   let cmd = btn["clickCommand"] as? [String: Any],
                   let browse = cmd["browseEndpoint"] as? [String: Any],
                   let browseId = browse["browseId"] as? String,
                   !browseId.isEmpty {
                    let params = browse["params"] as? String
                    let key = "\(browseId)|\(params ?? title)"
                    if seen.insert(key).inserted {
                        tiles.append(MoodTile(title: title, browseId: browseId, params: params))
                    }
                }
                for child in dict.values { walk(child) }
            } else if let arr = value as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(node)
        return tiles
    }

    private func selectFeaturedMoods(_ tiles: [MoodTile], limit: Int) -> [MoodTile] {
        guard tiles.count > limit else { return tiles }
        var picked: [MoodTile] = []
        var usedTitles = Set<String>()
        for target in Self.preferredMoodNames {
            if picked.count >= limit { break }
            if let match = tiles.first(where: { $0.title.lowercased() == target }) {
                picked.append(match)
                usedTitles.insert(match.title.lowercased())
            }
        }
        for tile in tiles where picked.count < limit {
            if usedTitles.insert(tile.title.lowercased()).inserted {
                picked.append(tile)
            }
        }
        return picked
    }

    private func extractTracksRecursively(from node: Any) -> [PlayableTrack] {
        var tracks: [PlayableTrack] = []
        var seen = Set<String>()
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any],
                   let track = parseResponsiveTrack(item),
                   let vid = track.videoId, seen.insert(vid).inserted {
                    tracks.append(track)
                } else if let card = dict["musicTwoRowItemRenderer"] as? [String: Any],
                          let track = parseTwoRowTrack(card),
                          let vid = track.videoId, seen.insert(vid).inserted {
                    tracks.append(track)
                }
                for child in dict.values { walk(child) }
            } else if let arr = value as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(node)
        return tracks
    }

    private func parseResponsiveTrack(_ item: [String: Any]) -> PlayableTrack? {
        guard let pid = videoId(from: item) else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        let title = columnText(flex.first) ?? "Unknown"
        let meta = flex.count > 1 ? (columnText(flex[1]) ?? "") : ""
        let parts = splitMetadata(meta)
        let artist = parts.first ?? "Unknown Artist"
        let album = parts.count >= 3 ? parts[1] : nil
        let duration = durationMs(in: parts) ?? durationMs(fromColumns: flex)
        let art = thumbnailURL(from: item["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: artist.isEmpty ? "Unknown Artist" : artist,
            album: album,
            artworkUrl: art,
            videoId: pid,
            durationMs: duration
        )
    }

    private func parseTwoRowTrack(_ card: [String: Any]) -> PlayableTrack? {
        let nav = card["navigationEndpoint"] as? [String: Any]
        let directVid = (nav?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        let overlay = (card["thumbnailOverlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any]
        let playButton = (overlay?["content"] as? [String: Any])?["musicPlayButtonRenderer"] as? [String: Any]
        let overlayVid = ((playButton?["playNavigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        guard let vid = (directVid?.isEmpty == false ? directVid : nil) ?? (overlayVid?.isEmpty == false ? overlayVid : nil) else {
            return nil
        }
        let title = textRuns(card["title"]) ?? "Unknown"
        let subtitle = textRuns(card["subtitle"]) ?? ""
        let parts = splitMetadata(subtitle)
        let artist = parts.first ?? subtitle
        let album = parts.count >= 3 ? parts[1] : nil
        let art = thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
            ?? thumbnailURL(from: card["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: artist.isEmpty ? "Unknown Artist" : artist,
            album: album,
            artworkUrl: art,
            videoId: vid,
            durationMs: durationMs(in: parts)
        )
    }

    private func videoId(from item: [String: Any]) -> String? {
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

    private func columnText(_ col: [String: Any]?) -> String? {
        guard let renderer = col?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] else {
            return nil
        }
        return textRuns(renderer["text"])
    }

    private func textRuns(_ value: Any?) -> String? {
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

    private func thumbnailURL(from container: [String: Any]?) -> String? {
        guard let container else { return nil }
        let renderer = (container["musicThumbnailRenderer"] as? [String: Any]) ?? container
        let thumbnail = renderer["thumbnail"] as? [String: Any]
        let thumbs = thumbnail?["thumbnails"] as? [[String: Any]]
        let raw = (thumbs?.last?["url"] as? String)
            ?? (thumbnail?["url"] as? String)
            ?? (container["url"] as? String)
        return normalizedArtworkURL(raw)
    }

    private func normalizedArtworkURL(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.hasPrefix("/") {
            value = "https://music.youtube.com" + value
        }
        if let range = value.range(of: "=w120-h120") {
            value = value.replacingCharacters(in: range, with: "=w544-h544")
        }
        return value
    }

    private func splitMetadata(_ raw: String) -> [String] {
        let normalized = raw.replacingOccurrences(of: " · ", with: " • ")
        return normalized.components(separatedBy: " • ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func durationMs(in parts: [String]) -> Int64? {
        for part in parts.reversed() {
            if let ms = parseDurationMs(part) { return ms }
        }
        return nil
    }

    private func durationMs(fromColumns flex: [[String: Any]]) -> Int64? {
        for column in flex.reversed() {
            if let text = columnText(column), let ms = parseDurationMs(text) {
                return ms
            }
        }
        return nil
    }

    private func parseDurationMs(_ raw: String) -> Int64? {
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
