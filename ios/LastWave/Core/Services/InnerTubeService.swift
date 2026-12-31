import Foundation

public struct VideoSearchPage: Sendable, Equatable {
    public let items: [PlayableTrack]
    public let continuation: String?

    public init(items: [PlayableTrack], continuation: String? = nil) {
        self.items = items
        self.continuation = continuation
    }
}

public actor InnerTubeService: InnerTubeServiceProtocol {
    public static let recommendedHomeRefreshInterval: TimeInterval = 3600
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

    private struct SearchCandidate: Sendable {
        let track: PlayableTrack
        let isTopResult: Bool
        let isSong: Bool
        let apiRank: Int
    }

    private static let maxHomePlaylistResolutions = 4
    private static let maxMoodResolutions = 6
    private static let maxTracksPerSection = 25
    private static let preferredMoodNames = [
        "chill", "focus", "workout", "feel good", "party", "sleep", "romance", "commute"
    ]
    private static let nonTrackTypes: Set<String> = [
        "artist", "album", "playlist", "podcast", "episode", "profile", "radio", "station"
    ]
    private static let mediaTypePrefixes: Set<String> = [
        "song", "video", "single", "ep", "album", "playlist", "podcast", "episode", "artist", "profile", "radio", "station", "audio"
    ]
    private static let skippedShelfTitles: Set<String> = [
        "artists", "albums", "playlists", "podcasts", "episodes", "profiles", "community playlists", "featured playlists", "singles", "eps"
    ]
    private static let noisePenaltyTokens: [String] = [
        "karaoke", "instrumental", "cover", "tribute", "8d", "slowed", "reverb", "nightcore", "sped up", "reaction", "tutorial", "piano", "ringtone", "remix", "live"
    ]
    private static let searchResultLimit = 30
    private static let artistResultLimit = 20
    private static let songsSearchParams = "EgWKAQIIAWoKEAMQBBAJEAoQBQ=="
    private static let artistsSearchParams = "EgWKAQIgAWoKEAMQBBAJEAoQBQ=="
    private static let videosSearchParams = "EgWKAQIQAWoKEAMQBBAJEAoQBQ=="
    private static let strictVariantTokens: [String] = [
        "karaoke", "instrumental", "cover", "tribute", "8d", "slowed", "reverb",
        "nightcore", "sped up", "speed up", "reaction", "tutorial", "piano",
        "ringtone", "remix", "live", "acoustic", "lo-fi", "lofi", "mashup",
        "bootleg", "flip", "vip", "demo", "unplugged", "orchestral", "acapella",
        "a cappella", "extended", "club mix", "bass boosted", "chipmunk",
        "1 hour", "loop", "teaser", "trailer", "parody", "remake", "rework",
        "reprise", "fan edit", "tiktok edit", "dub"
    ]
    private static let unofficialVideoTokens: [String] = [
        "music video", "lyric video", "lyrics", "mv", "visualizer"
    ]
    private static let noiseArtistTokens: [String] = [
        "karaoke", "cover", "tribute", "made famous by", "instrumental", "piano version", "lofi", "lo-fi"
    ]
    private static let noiseAlbumTokens: [String] = [
        "live", "karaoke", "tribute", "cover", "remix", "instrumental", "slowed", "sped up", "nightcore"
    ]
    private static let maxStreamCacheEntries = 64
    private static let streamCacheExpiryBufferSeconds: TimeInterval = 300
    private static let streamResolveTimeoutSeconds: TimeInterval = 6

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
    private var streamCache: [String: ResolvedAudioStream] = [:]
    private var lastWorkingProfileIndex: Int = 0
    private var inFlightStreams: [String: (id: UUID, task: Task<ResolvedAudioStream, Error>)] = [:]

    public init(http: HTTPClient = .shared, keychain: KeychainStore = .shared) {
        self.http = http
        self.keychain = keychain
    }

    public func search(query: String) async throws -> [PlayableTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let region = Locale.current.region?.identifier ?? "US"

        async let songsFetch = fetchSearchResult(query: trimmed, params: Self.songsSearchParams, regionCode: region)
        async let topFetch = fetchSearchResult(query: trimmed, params: nil, regionCode: region)

        var candidates: [SearchCandidate] = []
        var firstError: Error?

        switch await topFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                candidates.append(contentsOf: extractSearchCandidates(from: root, forceSong: false))
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            firstError = error
        }

        switch await songsFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                candidates.append(contentsOf: extractSearchCandidates(from: root, forceSong: true))
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            if firstError == nil { firstError = error }
        }

        if candidates.isEmpty, let firstError {
            throw firstError
        }
        return rankAndMergeSearchCandidates(candidates, query: trimmed)
    }

    public func searchVideos(query: String, continuation: String? = nil) async throws -> VideoSearchPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || (continuation?.isEmpty == false) else {
            return VideoSearchPage(items: [], continuation: nil)
        }
        let region = Locale.current.region?.identifier ?? "US"
        var body: [String: Any] = [
            "context": makeContext(for: Self.webRemixProfile, regionCode: region)
        ]
        if let continuation, !continuation.isEmpty {
            body["continuation"] = continuation
        } else {
            body["query"] = trimmed
            body["params"] = Self.videosSearchParams
        }
        let data = try await post(
            base: Self.musicBaseURL,
            endpoint: "search",
            body: body,
            profile: Self.webRemixProfile,
            apiKey: Self.fallbackWebKey,
            allowAnonymousRetry: true
        )
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return VideoSearchPage(items: [], continuation: nil)
        }
        captureVisitorData(from: root)
        let extracted = extractTracksRecursively(from: root)
        var seenVideoIds = Set<String>()
        var seenSignatures = Set<String>()
        var uniqueItems: [PlayableTrack] = []
        for track in extracted {
            guard let vid = track.videoId, !vid.isEmpty else { continue }
            guard seenVideoIds.insert(vid).inserted else { continue }
            let sig = "\(normalizeSearchText(track.title))|\(normalizeSearchText(track.artist))"
            guard seenSignatures.insert(sig).inserted else { continue }
            uniqueItems.append(track)
        }
        let nextToken = extractContinuationToken(in: root)
        return VideoSearchPage(items: uniqueItems, continuation: nextToken)
    }

    public func refreshVisitorDataFromSwJs() async {
        guard let url = URL(string: "https://music.youtube.com/sw.js_data") else { return }
        guard let resp = try? await http.send(
            url: url,
            headers: ["User-Agent": Self.webRemixProfile.userAgent],
            timeout: 6
        ), resp.isSuccess, var text = String(data: resp.data, encoding: .utf8) else {
            return
        }
        if text.hasPrefix(")]}'") {
            if let newline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newline)...])
            } else {
                text = String(text.dropFirst(4))
            }
        }
        guard let cleanData = text.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: cleanData) as? [Any],
              let parsed = findVisitorDataString(in: arr),
              !parsed.isEmpty else {
            return
        }
        visitorData = parsed
    }

    private func findVisitorDataString(in node: Any) -> String? {
        if let str = node as? String {
            if str.hasPrefix("Cg"), str.count >= 16, str.count <= 256 {
                return str
            }
            return nil
        }
        if let list = node as? [Any] {
            for item in list {
                if let found = findVisitorDataString(in: item) {
                    return found
                }
            }
        }
        return nil
    }

    private func extractContinuationToken(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let next = dict["nextContinuationData"] as? [String: Any],
               let token = next["continuation"] as? String,
               !token.isEmpty {
                return token
            }
            if let cmd = dict["continuationCommand"] as? [String: Any],
               let token = cmd["token"] as? String,
               !token.isEmpty {
                return token
            }
            for (_, value) in dict {
                if let found = extractContinuationToken(in: value) {
                    return found
                }
            }
        } else if let list = node as? [Any] {
            for item in list {
                if let found = extractContinuationToken(in: item) {
                    return found
                }
            }
        }
        return nil
    }

    public func searchOfficialSongs(
        title: String,
        artist: String,
        album: String? = nil,
        durationMs: Int64? = nil,
        isExplicit: Bool = false
    ) async throws -> [PlayableTrack] {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return [] }
        let primaryArtist = extractPrimaryArtistName(from: artist)
        let baseQuery = [trimmedTitle, primaryArtist].filter { !$0.isEmpty }.joined(separator: " ")
        let cleanAlbum = album?.trimmingCharacters(in: .whitespacesAndNewlines)
        let albumQuery: String? = {
            guard let cleanAlbum, !cleanAlbum.isEmpty, cleanAlbum.count >= 2 else { return nil }
            let normAlbum = normalizeSearchText(cleanAlbum)
            let normTitle = normalizeSearchText(trimmedTitle)
            if normAlbum.isEmpty || normAlbum == normTitle { return nil }
            return "\(baseQuery) \(cleanAlbum)"
        }()
        let region = Locale.current.region?.identifier ?? "US"

        async let primarySongsFetch = fetchSearchResult(query: baseQuery, params: Self.songsSearchParams, regionCode: region)
        async let secondaryFetch = fetchOptionalSearchResult(query: albumQuery, params: Self.songsSearchParams, regionCode: region)
        async let fallbackTopFetch = fetchSearchResult(query: baseQuery, params: nil, regionCode: region)

        var candidates: [SearchCandidate] = []
        var firstError: Error?

        switch await primarySongsFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                candidates.append(contentsOf: extractSearchCandidates(from: root, forceSong: true))
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            firstError = error
        }

        if let secResult = await secondaryFetch {
            switch secResult {
            case .success(let data):
                if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    captureVisitorData(from: root)
                    candidates.append(contentsOf: extractSearchCandidates(from: root, forceSong: true))
                }
            case .failure(let error):
                if isCancellation(error) { throw error }
                if firstError == nil { firstError = error }
            }
        }

        switch await fallbackTopFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                candidates.append(contentsOf: extractSearchCandidates(from: root, forceSong: false))
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            if firstError == nil { firstError = error }
        }

        if candidates.isEmpty, let firstError {
            throw firstError
        }

        let merged = mergeSearchCandidates(candidates)
        let scored = merged.map { candidate -> (track: PlayableTrack, score: Int, isSong: Bool, apiRank: Int) in
            let s = scoreOfficialSongMatch(
                candidate,
                wantedTitle: trimmedTitle,
                wantedArtist: artist,
                wantedAlbum: cleanAlbum,
                wantedDurationMs: durationMs,
                wantedExplicit: isExplicit
            )
            return (candidate.track, s, candidate.isSong, candidate.apiRank)
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.isSong != rhs.isSong { return lhs.isSong }
                return lhs.apiRank < rhs.apiRank
            }
            .prefix(8)
            .map { $0.track }
    }

    public func searchArtists(query: String) async throws -> [ArtistSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let region = Locale.current.region?.identifier ?? "US"

        async let artistsFetch = fetchSearchResult(query: trimmed, params: Self.artistsSearchParams, regionCode: region)
        async let topFetch = fetchSearchResult(query: trimmed, params: nil, regionCode: region)

        var entries: [(artist: ArtistSummary, isTopResult: Bool, isFiltered: Bool, apiRank: Int)] = []
        var firstError: Error?

        switch await topFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                entries.append(contentsOf: extractArtistCandidates(from: root, isFiltered: false))
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            firstError = error
        }

        switch await artistsFetch {
        case .success(let data):
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                captureVisitorData(from: root)
                entries.append(contentsOf: extractArtistCandidates(from: root, isFiltered: true))
            }
        case .failure(let error):
            if isCancellation(error) { throw error }
            if firstError == nil { firstError = error }
        }

        if entries.isEmpty, let firstError { throw firstError }

        var merged: [String: (artist: ArtistSummary, isTopResult: Bool, isFiltered: Bool, apiRank: Int)] = [:]
        var orderedIds: [String] = []
        for entry in entries {
            let id = entry.artist.id
            if let existing = merged[id] {
                merged[id] = (
                    ArtistSummary(
                        id: id,
                        name: existing.artist.name,
                        subtitle: existing.artist.subtitle ?? entry.artist.subtitle,
                        artworkUrl: existing.artist.artworkUrl ?? entry.artist.artworkUrl
                    ),
                    existing.isTopResult || entry.isTopResult,
                    existing.isFiltered || entry.isFiltered,
                    min(existing.apiRank, entry.apiRank)
                )
            } else {
                merged[id] = entry
                orderedIds.append(id)
            }
        }

        let normQuery = normalizeSearchText(trimmed)
        return orderedIds.compactMap { id -> (ArtistSummary, Int, Int)? in
            guard let entry = merged[id] else { return nil }
            let nameNorm = normalizeSearchText(entry.artist.name)
            var score = 0
            if !normQuery.isEmpty {
                if nameNorm == normQuery { score += 120 }
                else if nameNorm.hasPrefix(normQuery) { score += 65 }
                else if nameNorm.contains(normQuery) { score += 40 }
            }
            if entry.isTopResult { score += 55 }
            if entry.isFiltered { score += 25 }
            score += max(0, 20 - entry.apiRank * 3)
            return (entry.artist, score, entry.apiRank)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
        .prefix(Self.artistResultLimit)
        .map { $0.0 }
    }

    public func fetchArtistDetail(name: String) async throws -> ArtistDetail {
        let primary = extractPrimaryArtistName(from: name)
        guard !primary.isEmpty else { throw LastWaveError.notFound("Missing artist name.") }
        var matches = try await searchArtists(query: primary)
        if matches.isEmpty, primary != name.trimmingCharacters(in: .whitespacesAndNewlines) {
            matches = try await searchArtists(query: name)
        }
        guard let best = matches.first else {
            throw LastWaveError.notFound("Could not find artist \(primary).")
        }
        return try await fetchArtistDetail(browseId: best.id)
    }

    public func fetchArtistDetail(browseId: String) async throws -> ArtistDetail {
        let trimmed = browseId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LastWaveError.notFound("Missing artist browseId.") }
        let root = try await fetchBrowseRoot(browseId: trimmed, allowAnonymousRetry: true)

        let headerRoot = root["header"] as? [String: Any]
        let header = (headerRoot?["musicImmersiveHeaderRenderer"] as? [String: Any])
            ?? (headerRoot?["musicVisualHeaderRenderer"] as? [String: Any])
            ?? (headerRoot?["musicDetailHeaderRenderer"] as? [String: Any])
            ?? (headerRoot?["musicResponsiveHeaderRenderer"] as? [String: Any])

        let artistName = textRuns(header?["title"]) ?? "Artist"
        var description = textRuns(header?["description"])
        let subButton = ((header?["subscriptionButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any])
        let subscriberText = textRuns(header?["monthlyListenerCount"])
            ?? textRuns(subButton?["subscriberCountText"])
            ?? textRuns(subButton?["longSubscriberCountText"])
            ?? textRuns(header?["subtitle"])
        let bannerUrl = rawThumbnailURL(from: header?["thumbnail"] as? [String: Any])
        let avatarUrl = thumbnailURL(from: header?["foregroundThumbnail"] as? [String: Any])
            ?? thumbnailURL(from: header?["thumbnail"] as? [String: Any])

        var topTracks: [PlayableTrack] = []
        var moreTracksBrowseId: String?
        var moreTracksParams: String?
        var albums: [ArtistRelease] = []
        var singles: [ArtistRelease] = []
        var relatedArtists: [ArtistSummary] = []
        var seenTrackIds = Set<String>()
        var seenAlbumIds = Set<String>()
        var seenSingleIds = Set<String>()
        var seenRelatedIds = Set<String>()

        for entry in extractBrowseSectionContents(from: root) {
            if let shelf = entry["musicShelfRenderer"] as? [String: Any] {
                let items = shelf["contents"] as? [[String: Any]] ?? []
                for itemEntry in items {
                    if let item = itemEntry["musicResponsiveListItemRenderer"] as? [String: Any],
                       let parsed = parseResponsiveTrackWithKind(item, defaultIsSong: true),
                       let vid = parsed.track.videoId,
                       seenTrackIds.insert(vid).inserted {
                        let resolvedArtist = parsed.track.artist == "Unknown Artist" ? artistName : parsed.track.artist
                        topTracks.append(PlayableTrack(
                            title: parsed.track.title,
                            artist: resolvedArtist,
                            album: parsed.track.album,
                            artworkUrl: parsed.track.artworkUrl ?? avatarUrl,
                            videoId: vid,
                            durationMs: parsed.track.durationMs,
                            isExplicit: parsed.track.isExplicit,
                            artistBrowseId: parsed.track.artistBrowseId ?? trimmed
                        ))
                    }
                }
                if moreTracksBrowseId == nil,
                   let bottom = shelf["bottomEndpoint"] as? [String: Any],
                   let browse = bottom["browseEndpoint"] as? [String: Any],
                   let bid = browse["browseId"] as? String, !bid.isEmpty {
                    moreTracksBrowseId = bid
                    moreTracksParams = browse["params"] as? String
                }
            } else if let carousel = entry["musicCarouselShelfRenderer"] as? [String: Any] {
                let headerObj = (carousel["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
                let titleLower = (textRuns(headerObj?["title"]) ?? "").lowercased()
                let items = carousel["contents"] as? [[String: Any]] ?? []
                if titleLower.contains("single") || titleLower == "eps" {
                    for itemEntry in items {
                        if let card = itemEntry["musicTwoRowItemRenderer"] as? [String: Any],
                           let rel = parseArtistRelease(card, isSingle: true),
                           seenSingleIds.insert(rel.id).inserted {
                            singles.append(rel)
                        }
                    }
                } else if titleLower.contains("album") {
                    for itemEntry in items {
                        if let card = itemEntry["musicTwoRowItemRenderer"] as? [String: Any],
                           let rel = parseArtistRelease(card, isSingle: false),
                           seenAlbumIds.insert(rel.id).inserted {
                            albums.append(rel)
                        }
                    }
                } else if titleLower.contains("fans") || titleLower.contains("related") || titleLower.contains("similar") || titleLower == "artists" {
                    for itemEntry in items {
                        if let card = itemEntry["musicTwoRowItemRenderer"] as? [String: Any],
                           let summary = parseTwoRowArtist(card),
                           summary.id != trimmed,
                           seenRelatedIds.insert(summary.id).inserted {
                            relatedArtists.append(summary)
                        }
                    }
                }
            } else if description == nil,
                      let descShelf = entry["musicDescriptionShelfRenderer"] as? [String: Any] {
                description = textRuns(descShelf["description"])
            }
        }

        if topTracks.count < 15, let moreBrowseId = moreTracksBrowseId,
           let moreRoot = try? await fetchBrowseRoot(browseId: moreBrowseId, params: moreTracksParams, allowAnonymousRetry: true) {
            for track in extractTracksRecursively(from: moreRoot) {
                if let vid = track.videoId, seenTrackIds.insert(vid).inserted {
                    let resolvedArtist = track.artist == "Unknown Artist" ? artistName : track.artist
                    topTracks.append(PlayableTrack(
                        title: track.title,
                        artist: resolvedArtist,
                        album: track.album,
                        artworkUrl: track.artworkUrl ?? avatarUrl,
                        videoId: vid,
                        durationMs: track.durationMs,
                        isExplicit: track.isExplicit,
                        artistBrowseId: track.artistBrowseId ?? trimmed
                    ))
                    if topTracks.count >= 30 { break }
                }
            }
        }

        return ArtistDetail(
            id: trimmed,
            name: artistName,
            description: description,
            subscriberText: subscriberText,
            artworkUrl: avatarUrl ?? topTracks.first?.artworkUrl,
            bannerUrl: bannerUrl ?? avatarUrl ?? topTracks.first?.artworkUrl,
            topTracks: topTracks,
            albums: albums,
            singles: singles,
            relatedArtists: relatedArtists
        )
    }

    public func fetchReleaseTracks(browseId: String) async throws -> [PlayableTrack] {
        let trimmed = browseId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let root = try await fetchBrowseRoot(browseId: trimmed, allowAnonymousRetry: true)

        let headerRoot = root["header"] as? [String: Any]
        let header = (headerRoot?["musicDetailHeaderRenderer"] as? [String: Any])
            ?? (headerRoot?["musicResponsiveHeaderRenderer"] as? [String: Any])
        let releaseTitle = textRuns(header?["title"])
        let subtitleRuns = (header?["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]
        let headerArtistId = extractArtistBrowseId(from: subtitleRuns)
        let headerArtist = parseTrackMetadata(splitMetadata(textRuns(header?["subtitle"]) ?? "")).artist
        let headerArt = thumbnailURL(from: header?["thumbnail"] as? [String: Any])

        var tracks: [PlayableTrack] = []
        var seen = Set<String>()
        for entry in extractBrowseSectionContents(from: root) {
            let items: [[String: Any]]
            if let shelf = entry["musicShelfRenderer"] as? [String: Any] {
                items = shelf["contents"] as? [[String: Any]] ?? []
            } else if let shelf = entry["musicPlaylistShelfRenderer"] as? [String: Any] {
                items = shelf["contents"] as? [[String: Any]] ?? []
            } else {
                continue
            }
            for itemEntry in items {
                if let item = itemEntry["musicResponsiveListItemRenderer"] as? [String: Any],
                   let parsed = parseResponsiveTrackWithKind(item, defaultIsSong: true),
                   let vid = parsed.track.videoId,
                   seen.insert(vid).inserted {
                    tracks.append(PlayableTrack(
                        title: parsed.track.title,
                        artist: parsed.track.artist == "Unknown Artist" ? headerArtist : parsed.track.artist,
                        album: parsed.track.album ?? releaseTitle,
                        artworkUrl: parsed.track.artworkUrl ?? headerArt,
                        videoId: vid,
                        durationMs: parsed.track.durationMs,
                        isExplicit: parsed.track.isExplicit,
                        artistBrowseId: parsed.track.artistBrowseId ?? headerArtistId
                    ))
                }
            }
        }
        if tracks.isEmpty {
            tracks = extractTracksRecursively(from: root).map { track in
                PlayableTrack(
                    title: track.title,
                    artist: track.artist == "Unknown Artist" ? headerArtist : track.artist,
                    album: track.album ?? releaseTitle,
                    artworkUrl: track.artworkUrl ?? headerArt,
                    videoId: track.videoId,
                    durationMs: track.durationMs,
                    isExplicit: track.isExplicit,
                    artistBrowseId: track.artistBrowseId ?? headerArtistId
                )
            }
        }
        return tracks
    }

    private func fetchOptionalSearchResult(query: String?, params: String?, regionCode: String) async -> Result<Data, Error>? {
        guard let query else { return nil }
        return await fetchSearchResult(query: query, params: params, regionCode: regionCode)
    }

    private func fetchSearchResult(query: String, params: String?, regionCode: String) async -> Result<Data, Error> {
        var body: [String: Any] = [
            "context": makeContext(for: Self.webRemixProfile, regionCode: regionCode),
            "query": query
        ]
        if let params, !params.isEmpty {
            body["params"] = params
        }
        do {
            let data = try await post(
                base: Self.musicBaseURL,
                endpoint: "search",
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

    public func fetchQuickPicks() async throws -> [BrowseSection] {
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
        var seenTrackIds = Set<String>()
        var dedupedSections: [BrowseSection] = []
        for section in sections {
            let filtered = section.items.filter { track in
                guard let vid = track.videoId, !vid.isEmpty else { return true }
                return seenTrackIds.insert(vid).inserted
            }
            if !filtered.isEmpty {
                dedupedSections.append(BrowseSection(id: section.id, title: section.title, items: filtered))
            }
        }
        return dedupedSections.isEmpty ? sections : dedupedSections
    }

    public func fetchMoodRadios() async throws -> [BrowseSection] {
        let root = try await fetchBrowseRoot(browseId: "FEmusic_moods_and_genres", allowAnonymousRetry: true)

        var directShelves: [BrowseSection] = []
        collectShelves(in: root, out: &directShelves)
        if !directShelves.isEmpty {
            return directShelves
        }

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
        if let cached = cachedStream(for: videoId) {
            return cached
        }
        if let existing = inFlightStreams[videoId] {
            let existingTask = existing.task
            return try await withTaskCancellationHandler {
                try await existingTask.value
            } onCancel: {
                existingTask.cancel()
            }
        }
        let task = Task<ResolvedAudioStream, Error> {
            try await self.performResolveStream(videoId: videoId)
        }
        let taskId = UUID()
        inFlightStreams[videoId] = (taskId, task)
        defer {
            if inFlightStreams[videoId]?.id == taskId {
                inFlightStreams.removeValue(forKey: videoId)
            }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func prewarmStream(videoId: String) async {
        guard !videoId.isEmpty,
              cachedStream(for: videoId) == nil,
              inFlightStreams[videoId] == nil else {
            return
        }
        _ = try? await resolveStream(videoId: videoId)
    }

    private func cachedStream(for videoId: String) -> ResolvedAudioStream? {
        guard let cached = streamCache[videoId] else { return nil }
        let cutoff = Date().addingTimeInterval(Self.streamCacheExpiryBufferSeconds)
        if let expiresAt = cached.expiresAt, expiresAt > cutoff {
            return cached
        }
        streamCache.removeValue(forKey: videoId)
        return nil
    }

    private func cacheStream(_ stream: ResolvedAudioStream, for videoId: String) {
        let cutoff = Date().addingTimeInterval(Self.streamCacheExpiryBufferSeconds)
        guard let expiresAt = stream.expiresAt, expiresAt > cutoff else { return }
        streamCache = streamCache.filter { _, entry in
            guard let exp = entry.expiresAt else { return false }
            return exp > cutoff
        }
        if streamCache[videoId] == nil, streamCache.count >= Self.maxStreamCacheEntries {
            if let oldestKey = streamCache.min(by: { ($0.value.expiresAt ?? .distantPast) < ($1.value.expiresAt ?? .distantPast) })?.key {
                streamCache.removeValue(forKey: oldestKey)
            }
        }
        streamCache[videoId] = stream
    }

    private func performResolveStream(videoId: String) async throws -> ResolvedAudioStream {
        let catalog = Self.audioClientCatalog
        let start = catalog.indices.contains(lastWorkingProfileIndex) ? lastWorkingProfileIndex : 0
        var lastError: Error?
        var informativeError: Error?
        for offset in 0..<catalog.count {
            if Task.isCancelled { throw LastWaveError.cancelled }
            let index = (start + offset) % catalog.count
            let profile = catalog[index]
            do {
                if let stream = try await resolveWithProfile(videoId: videoId, profile: profile) {
                    lastWorkingProfileIndex = index
                    cacheStream(stream, for: videoId)
                    return stream
                }
            } catch {
                if isCancellation(error) { throw error }
                lastError = error
                if informativeError == nil, case LastWaveError.notFound = error {
                    informativeError = error
                }
            }
        }
        if let informativeError { throw informativeError }
        if let lastError { throw lastError }
        throw LastWaveError.notFound("No playable audio format found for \(videoId).")
    }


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
        let data = try await post(
            base: base,
            endpoint: "player",
            body: body,
            profile: profile,
            apiKey: key,
            timeout: Self.streamResolveTimeoutSeconds
        )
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
        let rawApproxMs = (format["approxDurationMs"] as? String).flatMap(Int64.init)
            ?? (format["approxDurationMs"] as? NSNumber)?.int64Value
        let videoLengthSec = ((root["videoDetails"] as? [String: Any])?["lengthSeconds"] as? String).flatMap(Int64.init)
            ?? ((root["videoDetails"] as? [String: Any])?["lengthSeconds"] as? NSNumber)?.int64Value
        let candidateDurationMs = rawApproxMs ?? videoLengthSec.map { $0 * 1000 }
        let validDurationMs = candidateDurationMs.flatMap { $0 > 0 ? $0 : nil }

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
            isChunkedRangeRequired: true,
            durationMs: validDurationMs
        )
    }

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
        let isLowBitrate = (itag == 139 || itag == 599 || mime.contains("mp4a.40.5") || (bitrate > 0 && bitrate < 64_000))
        var score = bitrate / 1000
        if isLowBitrate {
            score -= 800
        } else if mime.contains("mp4a") || mime.contains("audio/mp4") {
            score += 1000
        }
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
        allowAnonymousRetry: Bool = false,
        timeout: TimeInterval? = nil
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
        let resp = try await http.send(url: url, method: "POST", headers: headers, body: encoded, timeout: timeout)
        guard resp.isSuccess else {
            if sentAuth, allowAnonymousRetry, (resp.statusCode == 401 || resp.statusCode == 403) {
                return try await post(
                    base: base,
                    endpoint: endpoint,
                    body: body,
                    profile: profile,
                    apiKey: apiKey,
                    includeAuth: false,
                    allowAnonymousRetry: false,
                    timeout: timeout
                )
            }
            throw LastWaveError.httpError(statusCode: resp.statusCode, message: "InnerTube \(endpoint) HTTP \(resp.statusCode)")
        }
        return resp.data
    }

    private func makeContext(for profile: ClientProfile, regionCode: String = "US") -> [String: Any] {
        let safeRegion = regionCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var client: [String: Any] = [
            "clientName": profile.name,
            "clientVersion": profile.version,
            "hl": "en",
            "gl": safeRegion.count == 2 ? safeRegion : "US"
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

    private func extractSearchCandidates(from root: [String: Any], forceSong: Bool) -> [SearchCandidate] {
        var result: [SearchCandidate] = []
        var nextRank = 0

        if let sections = extractSearchSectionContents(from: root) {
            for entry in sections {
                if let card = entry["musicCardShelfRenderer"] as? [String: Any] {
                    if let parsed = parseCardShelfTrack(card) {
                        result.append(SearchCandidate(
                            track: parsed.track,
                            isTopResult: true,
                            isSong: forceSong || parsed.isSong,
                            apiRank: nextRank
                        ))
                        nextRank += 1
                    }
                    let nested = card["contents"] as? [[String: Any]] ?? []
                    for nestedEntry in nested {
                        if let item = nestedEntry["musicResponsiveListItemRenderer"] as? [String: Any],
                           let parsed = parseResponsiveTrackWithKind(item, defaultIsSong: forceSong) {
                            result.append(SearchCandidate(
                                track: parsed.track,
                                isTopResult: false,
                                isSong: forceSong || parsed.isSong,
                                apiRank: nextRank
                            ))
                            nextRank += 1
                        }
                    }
                } else if let shelf = entry["musicShelfRenderer"] as? [String: Any] {
                    let shelfTitle = (textRuns(shelf["title"]) ?? "").lowercased()
                    if Self.skippedShelfTitles.contains(shelfTitle) {
                        continue
                    }
                    let shelfIsSong = forceSong || shelfTitle.contains("song")
                    let shelfIsVideo = shelfTitle.contains("video")
                    let items = shelf["contents"] as? [[String: Any]] ?? []
                    for itemEntry in items {
                        if let item = itemEntry["musicResponsiveListItemRenderer"] as? [String: Any],
                           let parsed = parseResponsiveTrackWithKind(item, defaultIsSong: shelfIsSong && !shelfIsVideo) {
                            result.append(SearchCandidate(
                                track: parsed.track,
                                isTopResult: false,
                                isSong: forceSong || (parsed.isSong && !shelfIsVideo),
                                apiRank: nextRank
                            ))
                            nextRank += 1
                        }
                    }
                } else if let itemSection = entry["itemSectionRenderer"] as? [String: Any] {
                    let items = itemSection["contents"] as? [[String: Any]] ?? []
                    for itemEntry in items {
                        if let item = itemEntry["musicResponsiveListItemRenderer"] as? [String: Any],
                           let parsed = parseResponsiveTrackWithKind(item, defaultIsSong: forceSong) {
                            result.append(SearchCandidate(
                                track: parsed.track,
                                isTopResult: false,
                                isSong: forceSong || parsed.isSong,
                                apiRank: nextRank
                            ))
                            nextRank += 1
                        }
                    }
                }
            }
        }

        if result.isEmpty {
            let fallback = extractTracksRecursively(from: root)
            for (idx, track) in fallback.enumerated() {
                result.append(SearchCandidate(
                    track: track,
                    isTopResult: false,
                    isSong: forceSong,
                    apiRank: idx
                ))
            }
        }
        return result
    }

    private func extractSearchSectionContents(from root: [String: Any]) -> [[String: Any]]? {
        guard let contents = root["contents"] as? [String: Any] else { return nil }
        if let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
           let tabs = tabbed["tabs"] as? [[String: Any]], !tabs.isEmpty {
            let selectedTab = tabs.first { ($0["tabRenderer"] as? [String: Any])?["selected"] as? Bool == true } ?? tabs[0]
            let tabRenderer = selectedTab["tabRenderer"] as? [String: Any]
            let tabContent = tabRenderer?["content"] as? [String: Any]
            let sectionList = tabContent?["sectionListRenderer"] as? [String: Any]
            return sectionList?["contents"] as? [[String: Any]]
        }
        if let sectionList = contents["sectionListRenderer"] as? [String: Any] {
            return sectionList["contents"] as? [[String: Any]]
        }
        return nil
    }

    private func extractArtistCandidates(
        from root: [String: Any],
        isFiltered: Bool
    ) -> [(artist: ArtistSummary, isTopResult: Bool, isFiltered: Bool, apiRank: Int)] {
        var result: [(artist: ArtistSummary, isTopResult: Bool, isFiltered: Bool, apiRank: Int)] = []
        var nextRank = 0
        if let sections = extractSearchSectionContents(from: root) {
            for entry in sections {
                if let card = entry["musicCardShelfRenderer"] as? [String: Any],
                   let artist = parseCardShelfArtist(card) {
                    result.append((artist, true, isFiltered, nextRank))
                    nextRank += 1
                } else if let shelf = entry["musicShelfRenderer"] as? [String: Any] {
                    let titleLower = (textRuns(shelf["title"]) ?? "").lowercased()
                    if !isFiltered && !titleLower.contains("artist") { continue }
                    let items = shelf["contents"] as? [[String: Any]] ?? []
                    for itemEntry in items {
                        if let item = itemEntry["musicResponsiveListItemRenderer"] as? [String: Any],
                           let artist = parseResponsiveArtist(item) {
                            result.append((artist, false, isFiltered, nextRank))
                            nextRank += 1
                        }
                    }
                }
            }
        }
        return result
    }

    private func parseCardShelfArtist(_ card: [String: Any]) -> ArtistSummary? {
        let onTap = card["onTap"] as? [String: Any]
        guard let browse = onTap?["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String,
              browseId.hasPrefix("UC") else { return nil }
        let name = textRuns(card["title"]) ?? ""
        guard !name.isEmpty else { return nil }
        let subtitle = cleanArtistSubtitle(textRuns(card["subtitle"]))
        let art = thumbnailURL(from: card["thumbnail"] as? [String: Any])
            ?? thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
        return ArtistSummary(id: browseId, name: name, subtitle: subtitle, artworkUrl: art)
    }

    private func parseResponsiveArtist(_ item: [String: Any]) -> ArtistSummary? {
        let nav = item["navigationEndpoint"] as? [String: Any]
        guard let browse = nav?["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String,
              browseId.hasPrefix("UC") else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        guard let name = columnText(flex.first), !name.isEmpty else { return nil }
        let subtitle = cleanArtistSubtitle(flex.count > 1 ? columnText(flex[1]) : nil)
        let art = thumbnailURL(from: item["thumbnail"] as? [String: Any])
        return ArtistSummary(id: browseId, name: name, subtitle: subtitle, artworkUrl: art)
    }

    private func parseTwoRowArtist(_ card: [String: Any]) -> ArtistSummary? {
        let nav = card["navigationEndpoint"] as? [String: Any]
        guard let browse = nav?["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String,
              browseId.hasPrefix("UC"),
              let name = textRuns(card["title"]), !name.isEmpty else { return nil }
        let subtitle = cleanArtistSubtitle(textRuns(card["subtitle"]))
        let art = thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
            ?? thumbnailURL(from: card["thumbnail"] as? [String: Any])
        return ArtistSummary(id: browseId, name: name, subtitle: subtitle, artworkUrl: art)
    }

    private func parseArtistRelease(_ card: [String: Any], isSingle: Bool) -> ArtistRelease? {
        let nav = card["navigationEndpoint"] as? [String: Any]
        guard let browse = nav?["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String,
              !browseId.isEmpty,
              let title = textRuns(card["title"]), !title.isEmpty else { return nil }
        let subtitle = textRuns(card["subtitle"])
        let year = splitMetadata(subtitle ?? "").first { $0.count == 4 && Int($0) != nil }
        let art = thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
            ?? thumbnailURL(from: card["thumbnail"] as? [String: Any])
        return ArtistRelease(id: browseId, title: title, subtitle: subtitle, year: year, artworkUrl: art, isSingle: isSingle)
    }

    private func cleanArtistSubtitle(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let joined = splitMetadata(raw).filter { $0.lowercased() != "artist" }.joined(separator: " • ")
        return joined.isEmpty ? nil : joined
    }

    private func extractBrowseSectionContents(from root: [String: Any]) -> [[String: Any]] {
        guard let contents = root["contents"] as? [String: Any] else { return [] }
        if let single = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
           let tabs = single["tabs"] as? [[String: Any]], !tabs.isEmpty {
            let selected = tabs.first { ($0["tabRenderer"] as? [String: Any])?["selected"] as? Bool == true } ?? tabs[0]
            let content = (selected["tabRenderer"] as? [String: Any])?["content"] as? [String: Any]
            if let sectionList = content?["sectionListRenderer"] as? [String: Any],
               let items = sectionList["contents"] as? [[String: Any]] {
                return items
            }
        }
        if let twoCol = contents["twoColumnBrowseResultsRenderer"] as? [String: Any],
           let secondary = twoCol["secondaryContents"] as? [String: Any],
           let sectionList = secondary["sectionListRenderer"] as? [String: Any],
           let items = sectionList["contents"] as? [[String: Any]] {
            return items
        }
        return extractSearchSectionContents(from: root) ?? []
    }

    private func extractArtistBrowseId(from runs: [[String: Any]]?) -> String? {
        guard let runs else { return nil }
        for run in runs {
            if let nav = run["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let browseId = browse["browseId"] as? String,
               browseId.hasPrefix("UC") {
                return browseId
            }
        }
        return nil
    }

    private func extractPrimaryArtistName(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in [" feat. ", " ft. ", " Feat. ", " Ft. ", " & ", ", ", " x ", " X "] {
            if let range = trimmed.range(of: separator) {
                let first = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !first.isEmpty { return first }
            }
        }
        return trimmed
    }

    private func parseCardShelfTrack(_ card: [String: Any]) -> (track: PlayableTrack, isSong: Bool)? {
        let onTap = card["onTap"] as? [String: Any]
        var vid = (onTap?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        if vid == nil || vid?.isEmpty == true {
            let overlay = (card["thumbnailOverlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any]
            let playButton = (overlay?["content"] as? [String: Any])?["musicPlayButtonRenderer"] as? [String: Any]
            vid = ((playButton?["playNavigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        }
        if vid == nil || vid?.isEmpty == true {
            if let buttons = card["buttons"] as? [[String: Any]] {
                for btn in buttons {
                    let renderer = (btn["buttonRenderer"] as? [String: Any]) ?? btn
                    let cmd = renderer["command"] as? [String: Any]
                    if let btnVid = (cmd?["watchEndpoint"] as? [String: Any])?["videoId"] as? String, !btnVid.isEmpty {
                        vid = btnVid
                        break
                    }
                }
            }
        }
        guard let pid = vid, !pid.isEmpty else { return nil }
        let title = textRuns(card["title"]) ?? ""
        guard !title.isEmpty else { return nil }
        let subtitleRuns = (card["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]
        let artistBrowseId = extractArtistBrowseId(from: subtitleRuns)
        let subtitle = textRuns(card["subtitle"]) ?? ""
        let parts = splitMetadata(subtitle)
        if let first = parts.first?.lowercased(), Self.nonTrackTypes.contains(first) {
            return nil
        }
        let parsedMeta = parseTrackMetadata(parts)
        let isSong = parts.first?.lowercased() == "song"
        let art = thumbnailURL(from: card["thumbnail"] as? [String: Any])
            ?? thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
        let track = PlayableTrack(
            title: title,
            artist: parsedMeta.artist,
            album: parsedMeta.album,
            artworkUrl: art,
            videoId: pid,
            durationMs: parsedMeta.durationMs,
            isExplicit: isExplicitBadge(in: card),
            artistBrowseId: artistBrowseId
        )
        return (track, isSong)
    }

    private func mergeSearchCandidates(_ candidates: [SearchCandidate]) -> [SearchCandidate] {
        var mergedById: [String: SearchCandidate] = [:]
        var orderedIds: [String] = []

        for candidate in candidates {
            guard let vid = candidate.track.videoId, !vid.isEmpty else { continue }
            if let existing = mergedById[vid] {
                let keepIncomingTrack = candidate.isSong && !existing.isSong
                let baseTrack = keepIncomingTrack ? candidate.track : existing.track
                let otherTrack = keepIncomingTrack ? existing.track : candidate.track
                let betterArtist = (baseTrack.artist == "Unknown Artist" && otherTrack.artist != "Unknown Artist")
                    ? otherTrack.artist : baseTrack.artist
                let combinedTrack = PlayableTrack(
                    title: baseTrack.title,
                    artist: betterArtist,
                    album: baseTrack.album ?? otherTrack.album,
                    artworkUrl: baseTrack.artworkUrl ?? otherTrack.artworkUrl,
                    videoId: vid,
                    durationMs: baseTrack.durationMs ?? otherTrack.durationMs,
                    isExplicit: baseTrack.isExplicit || otherTrack.isExplicit,
                    artistBrowseId: baseTrack.artistBrowseId ?? otherTrack.artistBrowseId
                )
                mergedById[vid] = SearchCandidate(
                    track: combinedTrack,
                    isTopResult: existing.isTopResult || candidate.isTopResult,
                    isSong: existing.isSong || candidate.isSong,
                    apiRank: min(existing.apiRank, candidate.apiRank)
                )
            } else {
                mergedById[vid] = candidate
                orderedIds.append(vid)
            }
        }
        return orderedIds.compactMap { mergedById[$0] }
    }

    private func rankAndMergeSearchCandidates(_ candidates: [SearchCandidate], query: String) -> [PlayableTrack] {
        let merged = mergeSearchCandidates(candidates)
        var mergedById: [String: SearchCandidate] = [:]
        var orderedIds: [String] = []
        for candidate in merged {
            guard let vid = candidate.track.videoId, !vid.isEmpty else { continue }
            mergedById[vid] = candidate
            orderedIds.append(vid)
        }

        let normQuery = normalizeSearchText(query)
        let queryTokens = normQuery.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        let queryTokenSet = Set(queryTokens)

        let scored: [(candidate: SearchCandidate, score: Int)] = orderedIds.compactMap { vid in
            guard let candidate = mergedById[vid] else { return nil }
            let score = scoreSearchCandidate(candidate, normQuery: normQuery, queryTokens: queryTokens, queryTokenSet: queryTokenSet)
            return (candidate, score)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                if lhs.candidate.isSong != rhs.candidate.isSong { return lhs.candidate.isSong }
                return lhs.candidate.apiRank < rhs.candidate.apiRank
            }
            .prefix(Self.searchResultLimit)
            .map { $0.candidate.track }
    }

    private func scoreOfficialSongMatch(
        _ candidate: SearchCandidate,
        wantedTitle: String,
        wantedArtist: String,
        wantedAlbum: String?,
        wantedDurationMs: Int64?,
        wantedExplicit: Bool
    ) -> Int {
        let track = candidate.track
        let wantedCore = normalizeOriginalTitle(wantedTitle)
        let wantedBase = normalizeSearchText(stripParentheticals(wantedTitle))
        let candCore = normalizeOriginalTitle(track.title)
        let candBase = normalizeSearchText(stripParentheticals(track.title))

        var score = 0
        if !wantedCore.isEmpty && candCore == wantedCore {
            score += 130
        } else if !wantedBase.isEmpty && candBase == wantedBase {
            score += 90
        } else if wantedBase.count >= 4 && (candBase.hasPrefix(wantedBase) || wantedBase.hasPrefix(candBase)) {
            score += 45
        } else if wantedBase.count >= 4 && (candBase.contains(wantedBase) || wantedBase.contains(candBase)) {
            score += 25
        } else {
            score -= 140
        }

        let paddedCandTitle = " \(normalizeSearchText(track.title)) "
        let paddedWantedFull = " \(normalizeSearchText(wantedTitle)) \(normalizeSearchText(wantedAlbum ?? "")) "
        for token in Self.strictVariantTokens {
            let needle = " \(token) "
            let inCand = paddedCandTitle.contains(needle)
            let inWanted = paddedWantedFull.contains(needle)
            if inCand && !inWanted {
                score -= 95
            } else if inWanted && inCand {
                score += 30
            } else if inWanted && !inCand {
                score -= 45
            }
        }
        for token in Self.unofficialVideoTokens {
            if paddedCandTitle.contains(" \(token) ") {
                score -= 65
            }
        }

        let rawCandArtist = track.artist.lowercased().replacingOccurrences(of: " - topic", with: "")
        let paddedCandArtist = " \(normalizeSearchText(rawCandArtist)) "
        let paddedWantedArtist = " \(normalizeSearchText(wantedArtist)) "
        for token in Self.noiseArtistTokens {
            if paddedCandArtist.contains(" \(token) ") && !paddedWantedArtist.contains(" \(token) ") {
                score -= 120
                break
            }
        }

        if let candAlbumRaw = track.album, !candAlbumRaw.isEmpty {
            let paddedCandAlbum = " \(normalizeSearchText(candAlbumRaw)) "
            for token in Self.noiseAlbumTokens {
                if paddedCandAlbum.contains(" \(token) ") && !paddedWantedFull.contains(" \(token) ") {
                    score -= 35
                    break
                }
            }
        }

        if candidate.isSong {
            score += 65
        } else {
            score -= 20
        }
        if candidate.isTopResult {
            score += 25
        }

        let wantedArtists = splitArtistNames(wantedArtist)
        let candArtists = splitArtistNames(rawCandArtist)
        if !wantedArtists.isEmpty && !candArtists.isEmpty {
            let wantedPrimary = wantedArtists[0]
            let candPrimary = candArtists[0]
            if candPrimary == wantedPrimary {
                score += 50
            } else if candArtists.contains(wantedPrimary) || wantedArtists.contains(candPrimary) {
                score += 38
            }
            let candArtistTokens = Set(candArtists.flatMap { $0.split(separator: " ").map(String.init) })
            let wantedArtistTokens = Set(wantedArtists.flatMap { $0.split(separator: " ").map(String.init) })
            if !wantedArtistTokens.isEmpty {
                let overlap = wantedArtistTokens.intersection(candArtistTokens).count
                if overlap > 0 {
                    score += Int((Double(overlap) / Double(wantedArtistTokens.count)) * 35.0)
                } else {
                    score -= 65
                }
            }
        }

        if let wantedAlbum, !wantedAlbum.isEmpty, let candAlbum = track.album, !candAlbum.isEmpty {
            let normWantedAlbum = normalizeOriginalTitle(wantedAlbum)
            let normCandAlbum = normalizeOriginalTitle(candAlbum)
            if !normWantedAlbum.isEmpty && !normCandAlbum.isEmpty {
                if normCandAlbum == normWantedAlbum {
                    score += 35
                } else if min(normCandAlbum.count, normWantedAlbum.count) >= 4
                    && (normCandAlbum.contains(normWantedAlbum) || normWantedAlbum.contains(normCandAlbum)) {
                    score += 18
                }
            }
        }

        if let targetDur = wantedDurationMs, targetDur > 0, let candDur = track.durationMs, candDur > 0 {
            let diffMs = abs(candDur - targetDur)
            if diffMs <= 2_000 {
                score += 55
            } else if diffMs <= 5_000 {
                score += 38
            } else if diffMs <= 10_000 {
                score += 18
            } else if diffMs <= 20_000 {
                score -= 15
            } else if diffMs <= 35_000 {
                score -= 45
            } else {
                score -= 95
            }
        }

        if track.isExplicit == wantedExplicit {
            score += 10
        } else {
            score -= 10
        }
        score += max(0, 16 - candidate.apiRank * 2)
        return score
    }

    private func normalizeOriginalTitle(_ raw: String) -> String {
        var text = raw.lowercased()
        for label in [
            "(official audio)", "[official audio]", "(official video)", "[official video]",
            "(official music video)", "[official music video]", "(official lyric video)", "[official lyric video]",
            "(audio)", "[audio]", "(lyric video)", "[lyric video]", "(lyrics)", "[lyrics]",
            "(visualizer)", "[visualizer]", "(explicit)", "[explicit]", "(clean)", "[clean]",
            "(hd)", "[hd]", "(hq)", "[hq]", "(mv)", "[mv]"
        ] {
            text = text.replacingOccurrences(of: label, with: " ")
        }
        return normalizeSearchText(text)
    }

    private func splitArtistNames(_ raw: String) -> [String] {
        var normalized = raw.lowercased()
        for sep in [" feat. ", " feat ", " ft. ", " ft ", " & ", " x ", " and "] {
            normalized = normalized.replacingOccurrences(of: sep, with: ",")
        }
        return normalized
            .components(separatedBy: ",")
            .map { normalizeSearchText($0) }
            .filter { !$0.isEmpty }
    }

    private func isExplicitBadge(in item: [String: Any]) -> Bool {
        guard let badges = item["badges"] as? [[String: Any]] else { return false }
        for entry in badges {
            let renderer = entry["musicInlineBadgeRenderer"] as? [String: Any]
            let icon = renderer?["icon"] as? [String: Any]
            if (icon?["iconType"] as? String) == "MUSIC_EXPLICIT_BADGE" {
                return true
            }
        }
        return false
    }

    private func scoreSearchCandidate(
        _ candidate: SearchCandidate,
        normQuery: String,
        queryTokens: [String],
        queryTokenSet: Set<String>
    ) -> Int {
        let track = candidate.track
        let titleNorm = normalizeSearchText(track.title)
        let titleCore = normalizeSearchText(stripParentheticals(track.title))
        let artistNorm = normalizeSearchText(track.artist)
        let albumNorm = normalizeSearchText(track.album ?? "")
        let combined = "\(titleNorm) \(artistNorm) \(albumNorm)"
        let combinedTokens = Set(combined.split(separator: " ").map(String.init))

        var score = 0

        if !normQuery.isEmpty {
            if titleNorm == normQuery {
                score += 120
            } else if !titleCore.isEmpty && titleCore == normQuery {
                score += 105
            } else if titleNorm.hasPrefix(normQuery) || (!titleCore.isEmpty && titleCore.hasPrefix(normQuery)) {
                score += 65
            } else if titleNorm.contains(normQuery) {
                score += 42
            }

            if artistNorm == normQuery {
                score += 70
            } else if artistNorm.contains(normQuery) {
                score += 28
            }
        }

        if !queryTokens.isEmpty {
            var matched = 0
            for token in queryTokens {
                if combinedTokens.contains(token) || (token.count >= 3 && combined.contains(token)) {
                    matched += 1
                }
            }
            if matched == queryTokens.count {
                score += 75
            } else {
                score += Int((Double(matched) / Double(queryTokens.count)) * 45.0)
            }
        }

        if candidate.isTopResult { score += 55 }
        if candidate.isSong { score += 28 }
        score += max(0, 20 - candidate.apiRank * 4)

        if let ms = track.durationMs, ms >= 30_000 && ms <= 900_000 {
            score += 6
        }

        let titleTokens = Set(titleNorm.split(separator: " ").map(String.init))
        let paddedTitle = " \(titleNorm) "
        let paddedQuery = " \(normQuery) "
        for penaltyToken in Self.noisePenaltyTokens {
            let isPhrase = penaltyToken.contains(" ")
            let tokenPresentInTitle = isPhrase ? paddedTitle.contains(" \(penaltyToken) ") : titleTokens.contains(penaltyToken)
            let tokenRequested = isPhrase ? paddedQuery.contains(" \(penaltyToken) ") : queryTokenSet.contains(penaltyToken)
            if tokenPresentInTitle && !tokenRequested {
                score -= 35
                break
            }
        }
        return score
    }

    private func normalizeSearchText(_ raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        var cleaned = ""
        cleaned.reserveCapacity(folded.count)
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                cleaned.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                cleaned.append(" ")
                lastWasSpace = true
            }
        }
        return cleaned.trimmingCharacters(in: .whitespaces)
    }

    private func stripParentheticals(_ raw: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "[\\(\\[\\{].*?[\\)\\]\\}]", options: []) else {
            return raw
        }
        let range = NSRange(raw.startIndex..., in: raw)
        return regex.stringByReplacingMatches(in: raw, options: [], range: range, withTemplate: " ")
    }

    private func parseTrackMetadata(_ parts: [String]) -> (artist: String, album: String?, durationMs: Int64?) {
        var artist = ""
        var album: String?
        let duration = durationMs(in: parts)
        var textParts: [String] = []

        for (index, rawPart) in parts.enumerated() {
            let trimmed = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let lower = trimmed.lowercased()
            if index == 0 && Self.mediaTypePrefixes.contains(lower) { continue }
            if parseDurationMs(trimmed) != nil { continue }
            if isStatsMetadataPart(lower) { continue }
            if trimmed.count == 4, let year = Int(trimmed), year >= 1900 && year <= 2100 { continue }
            textParts.append(trimmed)
        }

        if let first = textParts.first {
            artist = first
        }
        if textParts.count >= 2 {
            album = textParts[1]
        }
        return (artist.isEmpty ? "Unknown Artist" : artist, album, duration)
    }

    private func isStatsMetadataPart(_ lower: String) -> Bool {
        if lower.hasPrefix("monthly audience") || lower.hasPrefix("monthly listener") {
            return true
        }
        let suffixes = [" views", " view", " plays", " play", " likes", " like", " subscribers", " subscriber"]
        guard let firstScalar = lower.unicodeScalars.first, CharacterSet.decimalDigits.contains(firstScalar) else {
            return false
        }
        return suffixes.contains { lower.hasSuffix($0) }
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
                for key in dict.keys.sorted() {
                    if let child = dict[key] { walk(child) }
                }
            } else if let arr = value as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(node)
        return tracks
    }

    private func parseResponsiveTrack(_ item: [String: Any]) -> PlayableTrack? {
        parseResponsiveTrackWithKind(item, defaultIsSong: false)?.track
    }

    private func parseResponsiveTrackWithKind(_ item: [String: Any], defaultIsSong: Bool) -> (track: PlayableTrack, isSong: Bool)? {
        guard let pid = videoId(from: item) else { return nil }
        let flex = item["flexColumns"] as? [[String: Any]] ?? []
        let title = columnText(flex.first) ?? "Unknown"
        let metaRenderer = flex.count > 1 ? (flex[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]) : nil
        let metaRuns = (metaRenderer?["text"] as? [String: Any])?["runs"] as? [[String: Any]]
        let artistBrowseId = extractArtistBrowseId(from: metaRuns)
        let meta = flex.count > 1 ? (columnText(flex[1]) ?? "") : ""
        let parts = splitMetadata(meta)
        if let first = parts.first?.lowercased(), Self.nonTrackTypes.contains(first) {
            return nil
        }
        let parsedMeta = parseTrackMetadata(parts)
        let duration = parsedMeta.durationMs ?? durationMs(fromColumns: flex)
        let art = thumbnailURL(from: item["thumbnail"] as? [String: Any])
        let isSong = defaultIsSong || parts.first?.lowercased() == "song"
        let track = PlayableTrack(
            title: title,
            artist: parsedMeta.artist,
            album: parsedMeta.album,
            artworkUrl: art,
            videoId: pid,
            durationMs: duration,
            isExplicit: isExplicitBadge(in: item),
            artistBrowseId: artistBrowseId
        )
        return (track, isSong)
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
        let subtitleRuns = (card["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]
        let artistBrowseId = extractArtistBrowseId(from: subtitleRuns)
        let subtitle = textRuns(card["subtitle"]) ?? ""
        let parts = splitMetadata(subtitle)
        let parsedMeta = parseTrackMetadata(parts)
        let art = thumbnailURL(from: card["thumbnailRenderer"] as? [String: Any])
            ?? thumbnailURL(from: card["thumbnail"] as? [String: Any])
        return PlayableTrack(
            title: title,
            artist: parsedMeta.artist,
            album: parsedMeta.album,
            artworkUrl: art,
            videoId: vid,
            durationMs: parsedMeta.durationMs,
            artistBrowseId: artistBrowseId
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

    private func rawThumbnailURL(from container: [String: Any]?) -> String? {
        guard let container else { return nil }
        let renderer = (container["musicThumbnailRenderer"] as? [String: Any]) ?? container
        let thumbnail = renderer["thumbnail"] as? [String: Any]
        let thumbs = thumbnail?["thumbnails"] as? [[String: Any]]
        guard var value = ((thumbs?.last?["url"] as? String)
            ?? (thumbnail?["url"] as? String)
            ?? (container["url"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.hasPrefix("/") {
            value = "https://music.youtube.com" + value
        }
        return value
    }

    private func thumbnailURL(from container: [String: Any]?) -> String? {
        normalizedArtworkURL(rawThumbnailURL(from: container))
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
        } else if let range = value.range(of: "=w60-h60") {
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
