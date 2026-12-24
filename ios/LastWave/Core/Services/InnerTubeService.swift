import Foundation

/// InnerTube / Limusic API client aligned with `LastWave-Native` `InnerTubeMusicApi.kt` & `InnerTubeMusicModels.kt`:
/// - `VISIONOS` / `VISIONOS_1_02` -> `ANDROID_VR` -> `ANDROID_MUSIC` -> `TVHTML5_SIMPLY_EMBEDDED_PLAYER`
/// - Avoids `IOS` / `IOS_MUSIC` for audio (Apple-attested GVS tokens)
/// - Strips web `Origin`/`Referer` on stream requests minted by `VISIONOS`, `ANDROID_VR`, `TVHTML5_SIMPLY`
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
            name: "ANDROID_MUSIC",
            clientIdHeader: "21",
            version: "8.25.52",
            userAgent: "com.google.android.apps.youtube.music/8.25.52 (Linux; U; Android 14; gzip)",
            useMusicPlayerEndpoint: true,
            stripsMediaHeaders: false,
            extraClientFields: [:],
            androidSdkVersion: 34
        ),
        ClientProfile(
            name: "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
            clientIdHeader: "85",
            version: "2.0",
            userAgent: "Mozilla/5.0 (SmartHub; SMART-TV; U; Linux/SmartTV) AppleWebKit/531.2+ (KHTML, like Gecko) WebBrowser/1.0",
            useMusicPlayerEndpoint: false,
            stripsMediaHeaders: false,
            extraClientFields: [:],
            androidSdkVersion: nil
        )
    ]

    private let http: HTTPClient
    private let keychain: KeychainStore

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
        let data = try await post(base: Self.musicBaseURL, endpoint: "search", body: body, profile: Self.webRemixProfile, apiKey: Self.fallbackWebKey)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return extractTracksRecursively(from: root)
    }

    public func fetchQuickPicks() async throws -> [BrowseSection] {
        try await fetchBrowseSections(browseId: "FEmusic_home", fallbackTitle: "Quick Picks")
    }

    public func fetchMoodRadios() async throws -> [BrowseSection] {
        try await fetchBrowseSections(browseId: "FEmusic_moods_and_genres", fallbackTitle: "Mood Radios")
    }

    public func resolveStream(videoId: String) async throws -> ResolvedAudioStream {
        guard !videoId.isEmpty else {
            throw LastWaveError.notFound("Missing videoId for stream resolution.")
        }

        var lastError: Error = LastWaveError.notFound("No playable audio format found for \(videoId).")
        for profile in Self.audioClientCatalog {
            do {
                if let stream = try await resolveWithProfile(videoId: videoId, profile: profile) {
                    return stream
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - Helpers

    private func fetchBrowseSections(browseId: String, fallbackTitle: String) async throws -> [BrowseSection] {
        let body: [String: Any] = [
            "context": makeContext(for: Self.webRemixProfile),
            "browseId": browseId
        ]
        let data = try await post(base: Self.musicBaseURL, endpoint: "browse", body: body, profile: Self.webRemixProfile, apiKey: Self.fallbackWebKey)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }

        var sections: [BrowseSection] = []
        collectShelves(in: root, out: &sections)
        if sections.isEmpty {
            let tracks = extractTracksRecursively(from: root)
            if !tracks.isEmpty {
                sections.append(BrowseSection(id: browseId, title: fallbackTitle, items: tracks))
            }
        }
        return sections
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
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let streaming = root["streamingData"] as? [String: Any],
              let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] else {
            return nil
        }

        let audioFormats = adaptive.filter { fmt in
            let mime = (fmt["mimeType"] as? String ?? "").lowercased()
            return mime.hasPrefix("audio/") && (fmt["url"] as? String)?.isEmpty == false
        }
        guard !audioFormats.isEmpty else { return nil }

        guard let best = audioFormats.max(by: { formatScore($0) < formatScore($1) }),
              let urlStr = best["url"] as? String,
              let url = URL(string: urlStr) else {
            return nil
        }

        let mime = (best["mimeType"] as? String) ?? "audio/mp4"
        let bitrateBps = (best["bitrate"] as? NSNumber)?.intValue ?? 128_000
        let sampleRate = (best["audioSampleRate"] as? String).flatMap(Double.init)
        let loudness = ((root["playerConfig"] as? [String: Any])?["audioConfig"] as? [String: Any])?["loudnessDb"] as? Double
        let expiresIn = (streaming["expiresInSeconds"] as? String).flatMap(Double.init) ?? 18_000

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

    private func formatScore(_ fmt: [String: Any]) -> Int {
        let mime = (fmt["mimeType"] as? String ?? "").lowercased()
        let itag = (fmt["itag"] as? Int) ?? 0
        let bitrate = (fmt["bitrate"] as? Int) ?? 0
        var score = bitrate / 1000
        if mime.contains("mp4a") || mime.contains("audio/mp4") { score += 1000 }
        if itag == 141 { score += 400 }
        if itag == 140 { score += 300 }
        if itag == 251 { score += 150 }
        return score
    }

    private func post(base: String, endpoint: String, body: [String: Any], profile: ClientProfile, apiKey: String) async throws -> Data {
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
        if let cookie = await keychain.string(forKey: CredentialKeys.youtubeCookie),
           let sapisid = await keychain.string(forKey: CredentialKeys.youtubeSapisid),
           profile.name == "WEB_REMIX" {
            headers["Cookie"] = cookie
            headers["Authorization"] = CryptoHelpers.sapisidHashHeader(sapisid: sapisid)
            headers["X-Goog-AuthUser"] = (await keychain.string(forKey: CredentialKeys.youtubeAuthUser)) ?? "0"
        }
        let encoded = try JSONSerialization.data(withJSONObject: body)
        let resp = try await http.send(url: url, method: "POST", headers: headers, body: encoded)
        guard resp.isSuccess else {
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
        for (k, v) in profile.extraClientFields {
            client[k] = v
        }
        if let sdk = profile.androidSdkVersion {
            client["androidSdkVersion"] = sdk
        }
        return ["client": client]
    }

    private func collectShelves(in node: Any, out: inout [BrowseSection]) {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicCarouselShelfRenderer"] as? [String: Any] {
                let headerRuns = ((shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any])
                    .flatMap { ($0["title"] as? [String: Any])?["runs"] as? [[String: Any]] }
                let title = headerRuns?.first?["text"] as? String ?? "Section"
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
        guard let pid = (item["playlistItemData"] as? [String: Any])?["videoId"] as? String else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        let title = columnText(flex.first) ?? "Unknown"
        let meta = flex.count > 1 ? (columnText(flex[1]) ?? "") : ""
        let artist = meta.components(separatedBy: " • ").first ?? meta
        let art = thumbnailURL(from: item["thumbnail"] as? [String: Any])
        return PlayableTrack(title: title, artist: artist, artworkUrl: art, videoId: pid)
    }

    private func parseTwoRowTrack(_ card: [String: Any]) -> PlayableTrack? {
        guard let nav = card["navigationEndpoint"] as? [String: Any],
              let watch = nav["watchEndpoint"] as? [String: Any],
              let vid = watch["videoId"] as? String else { return nil }
        let title = ((card["title"] as? [String: Any])?["runs"] as? [[String: Any]])?.first?["text"] as? String ?? "Unknown"
        let subtitle = ((card["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
        let artist = subtitle.components(separatedBy: " • ").first ?? subtitle
        let art = thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
        return PlayableTrack(title: title, artist: artist, artworkUrl: art, videoId: vid)
    }

    private func columnText(_ col: [String: Any]?) -> String? {
        let renderer = col?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
        let runs = (renderer?["text"] as? [String: Any])?["runs"] as? [[String: Any]]
        return runs?.compactMap { $0["text"] as? String }.joined()
    }

    private func thumbnailURL(from container: [String: Any]?) -> String? {
        let thumbs = (container?["musicThumbnailRenderer"] as? [String: Any])
            .flatMap { ($0["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]] }
        return thumbs?.last?["url"] as? String
    }
}
