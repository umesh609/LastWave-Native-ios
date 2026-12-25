import Foundation

/// Modular Addon Registry supporting:
/// - Lossless Hi-Res FLAC addons (up to 24-bit / 192 kHz) with Race/Order resolution
/// - SponsorBlock skip segments (`sponsor.ajay.app/api/skipSegments`)
/// - Metadata & Cover Art providers (iTunes Search + MusicBrainz + Cover Art Archive)
/// - External Lyric provider URLs registered by addons
public actor AddonRegistry: AddonRegistryProtocol {
    public static let shared = AddonRegistry()

    private let http: HTTPClient
    private let defaultsKey = "addons.installed.v1"
    private let sponsorCacheTTL: TimeInterval = 3600
    private let failureCooldownThreshold = 3
    private let failureCooldownDuration: TimeInterval = 30

    private var addons: [InstalledAddon] = []
    private var sponsorCache: [String: (fetchedAt: Date, segments: [SponsorBlockSegment])] = [:]
    private var consecutiveFailures = 0
    private var cooldownUntil: Date?

    public init(http: HTTPClient = .shared) {
        self.http = http
        if let data = AppGroupSync.shared.defaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([InstalledAddon].self, from: data) {
            self.addons = decoded
        }
    }

    public func listAddons() -> [InstalledAddon] {
        addons.sorted { $0.priority < $1.priority }
    }

    public func installAddon(from url: URL) async throws -> InstalledAddon {
        let baseURL = normalizeBaseURL(url)
        guard let manifestURL = URL(string: "\(baseURL.absoluteString)/manifest.json") else {
            throw LastWaveError.invalidURL(url.absoluteString)
        }
        let manifest: AddonManifest = try await http.getJSON(url: manifestURL, timeout: 8)
        let id = manifest.id.isEmpty ? (baseURL.host ?? UUID().uuidString) : manifest.id
        let name = manifest.name.isEmpty ? id : manifest.name

        var kinds: [AddonKind] = []
        if manifest.resources.isEmpty || manifest.declares("stream") || manifest.declares("search") {
            kinds.append(.losslessAudio)
        }
        if manifest.declares("lyrics") { kinds.append(.lyrics) }
        if manifest.declares("metadata") { kinds.append(.metadata) }
        if manifest.declares("coverArt") || manifest.declares("artwork") { kinds.append(.coverArt) }
        if manifest.declares("sponsorBlock") { kinds.append(.sponsorBlock) }
        if kinds.isEmpty { kinds = [.losslessAudio] }

        let addon = InstalledAddon(
            id: id,
            name: name,
            baseURL: baseURL,
            version: manifest.version.isEmpty ? "1.0.0" : manifest.version,
            kinds: kinds,
            isEnabled: true,
            priority: addons.count,
            maxBitDepth: manifest.maxBitDepth ?? 24,
            maxSampleRateHz: manifest.maxSampleRateHz ?? 192_000
        )

        addons.removeAll { $0.id == addon.id || $0.baseURL == addon.baseURL }
        addons.append(addon)
        persistAddons()
        return addon
    }

    public func removeAddon(id: String) async {
        addons.removeAll { $0.id == id }
        persistAddons()
    }

    /// Merges addons restored from a backup without dropping already-installed addons.
    public func importAddons(_ incoming: [InstalledAddon]) async {
        guard !incoming.isEmpty else { return }
        for addon in incoming {
            if let index = addons.firstIndex(where: { $0.id == addon.id }) {
                addons[index] = addon
            } else {
                var restored = addon
                restored.priority = addons.count
                addons.append(restored)
            }
        }
        persistAddons()
    }

    public func setAddonEnabled(id: String, enabled: Bool) async {
        guard let idx = addons.firstIndex(where: { $0.id == id }) else { return }
        addons[idx].isEnabled = enabled
        persistAddons()
    }

    public func checkHealth(id: String) async -> AddonHealth {
        guard let addon = addons.first(where: { $0.id == id }) else {
            return .rejected(reason: "Addon not installed")
        }
        guard let manifestURL = URL(string: "\(addon.baseURL.absoluteString)/manifest.json") else {
            return .rejected(reason: "Invalid base URL")
        }
        do {
            let response = try await http.send(url: manifestURL, timeout: 6)
            if response.isSuccess {
                let manifest = try? JSONDecoder().decode(AddonManifest.self, from: response.data)
                return .ok(info: manifest.map { "\($0.name) v\($0.version)" })
            }
            return .rejected(reason: "HTTP \(response.statusCode)")
        } catch {
            return .unreachable(reason: error.localizedDescription)
        }
    }

    // MARK: - Lossless Hi-Res FLAC Resolution (up to 24-bit/192kHz)

    public func resolveLosslessStream(
        for track: PlayableTrack,
        preferredQuality: AudioQualityTier
    ) async -> ResolvedAudioStream? {
        guard preferredQuality != .youtube else { return nil }
        if let cd = cooldownUntil, cd > Date() { return nil }

        let enabled = addons
            .filter { $0.isEnabled && $0.kinds.contains(.losslessAudio) }
            .sorted { $0.priority < $1.priority }
        guard !enabled.isEmpty else { return nil }

        let query = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }

        let resolved: ResolvedAudioStream?
        if enabled.count > 1 {
            resolved = await raceAddons(enabled, query: query, track: track, preferredQuality: preferredQuality)
        } else {
            resolved = await resolveFromAddon(enabled[0], query: query, track: track, preferredQuality: preferredQuality)
        }

        if let resolved {
            consecutiveFailures = 0
            cooldownUntil = nil
            return resolved
        }

        consecutiveFailures += 1
        if consecutiveFailures >= failureCooldownThreshold {
            cooldownUntil = Date().addingTimeInterval(failureCooldownDuration)
        }
        return nil
    }

    private func raceAddons(
        _ targets: [InstalledAddon],
        query: String,
        track: PlayableTrack,
        preferredQuality: AudioQualityTier
    ) async -> ResolvedAudioStream? {
        await withTaskGroup(of: ResolvedAudioStream?.self) { group in
            for addon in targets {
                group.addTask { [weak self] in
                    guard let self else { return nil }
                    return await self.resolveFromAddon(addon, query: query, track: track, preferredQuality: preferredQuality)
                }
            }
            for await candidate in group {
                if let winner = candidate {
                    group.cancelAll()
                    return winner
                }
            }
            return nil
        }
    }

    private func resolveFromAddon(
        _ addon: InstalledAddon,
        query: String,
        track: PlayableTrack,
        preferredQuality: AudioQualityTier
    ) async -> ResolvedAudioStream? {
        let qualityOrder = preferredQuality.attemptOrder
        for tier in qualityOrder {
            guard var searchComps = URLComponents(string: "\(addon.baseURL.absoluteString)/search") else { continue }
            let atmosParam = tier == .dolbyAtmos ? "auto" : "none"
            searchComps.queryItems = [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "quality", value: tier.addonQueryParameter),
                URLQueryItem(name: "atmos", value: atmosParam)
            ]
            guard let searchURL = searchComps.url,
                  let resp = try? await http.send(url: searchURL, headers: ["User-Agent": "LastWave-Player/1.0"], timeout: 10),
                  resp.isSuccess,
                  let json = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let tracks = json["tracks"] as? [[String: Any]] else { continue }

            guard let match = selectBestTrack(tracks, target: track) else { continue }
            let bitDepth = extractInt(match, keys: ["bitDepth", "bit_depth", "bitsPerSample", "bits_per_sample"]) ?? (tier == .maxHiRes192 || tier == .hiRes96 ? 24 : 16)
            let sampleRate = extractDouble(match, keys: ["sampleRate", "sample_rate", "clockRate", "samplingRate"]) ?? (tier == .maxHiRes192 ? 192_000 : tier == .hiRes96 ? 96_000 : 44_100)
            let clampedDepth = min(bitDepth, addon.maxBitDepth)
            let clampedRate = min(sampleRate, addon.maxSampleRateHz)

            if let direct = (match["streamURL"] as? String) ?? (match["streamUrl"] as? String),
               let directURL = URL(string: direct), !isDecoyURL(direct) {
                return ResolvedAudioStream(
                    url: directURL,
                    mimeType: "audio/flac",
                    codec: "flac",
                    bitDepth: clampedDepth,
                    sampleRateHz: clampedRate,
                    qualityTier: tier,
                    sourceName: addon.name,
                    isLossless: tier == .cdLossless || tier == .hiRes96 || tier == .maxHiRes192,
                    isDolbyAtmos: tier == .dolbyAtmos
                )
            }

            guard let rawId = match["id"].map({ "\($0)" }), !rawId.isEmpty,
                  var streamComps = URLComponents(string: "\(addon.baseURL.absoluteString)/stream/\(rawId)") else {
                continue
            }
            streamComps.queryItems = [
                URLQueryItem(name: "quality", value: tier.addonQueryParameter),
                URLQueryItem(name: "atmos", value: atmosParam)
            ]
            guard let streamURLReq = streamComps.url else { continue }
            let streamHeaders = [
                "X-LW-Intent": "stream",
                "User-Agent": "LastWave-Player/1.0"
            ]
            var streamResp = try? await http.send(url: streamURLReq, headers: streamHeaders, timeout: 10)
            if streamResp?.statusCode == 429 {
                let retryAfter = min(2.0, max(1.0, streamResp?.headers["retry-after"].flatMap(Double.init) ?? 1.0))
                try? await Task.sleep(for: .seconds(retryAfter))
                streamResp = try? await http.send(url: streamURLReq, headers: streamHeaders, timeout: 10)
            }
            guard let streamResp, streamResp.isSuccess,
                  let streamJSON = try? JSONSerialization.jsonObject(with: streamResp.data) as? [String: Any] else {
                continue
            }
            let urlKeys = ["url", "directUrl", "streamUrl", "downloadUrl", "mediaUrl"]
            guard let resolvedStr = urlKeys.compactMap({ streamJSON[$0] as? String }).first(where: { !$0.isEmpty && !isDecoyURL($0) }),
                  let resolvedURL = URL(string: resolvedStr) else { continue }

            let codec = (streamJSON["codec"] as? String) ?? "flac"
            let finalDepth = extractInt(streamJSON, keys: ["bitDepth", "bit_depth"]) ?? clampedDepth
            let finalRate = extractDouble(streamJSON, keys: ["sampleRate", "sample_rate"]) ?? clampedRate
            let isAtmos = (streamJSON["atmos"] as? Bool) == true || codec.lowercased().contains("ec-3") || codec.lowercased().contains("eac3")
            let isLossless = !isAtmos && (codec.lowercased().contains("flac") || codec.lowercased().contains("alac"))

            return ResolvedAudioStream(
                url: resolvedURL,
                mimeType: isLossless ? "audio/flac" : "audio/mp4",
                codec: codec,
                bitrateKbps: extractInt(streamJSON, keys: ["bitrate"]),
                bitDepth: finalDepth,
                sampleRateHz: finalRate,
                qualityTier: tier,
                sourceName: addon.name,
                isLossless: isLossless,
                isDolbyAtmos: isAtmos
            )
        }
        return nil
    }

    // MARK: - SponsorBlock

    public func fetchSponsorBlockSegments(videoId: String) async -> [SponsorBlockSegment] {
        guard !videoId.isEmpty else { return [] }
        if let cached = sponsorCache[videoId], Date().timeIntervalSince(cached.fetchedAt) < sponsorCacheTTL {
            return cached.segments
        }
        guard var comps = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments") else { return [] }
        let categories = SponsorBlockCategory.allCases.map(\.rawValue)
        comps.queryItems = [URLQueryItem(name: "videoID", value: videoId)]
            + categories.map { URLQueryItem(name: "category", value: $0) }
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: ["User-Agent": "LastWave-iOS/1.0"], timeout: 6),
              resp.isSuccess,
              let raw = try? JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]] else {
            sponsorCache[videoId] = (Date(), [])
            return []
        }

        let segments: [SponsorBlockSegment] = raw.compactMap { obj in
            guard let catRaw = obj["category"] as? String,
                  let cat = SponsorBlockCategory(rawValue: catRaw),
                  let times = obj["segment"] as? [Double], times.count >= 2, times[1] > times[0] else {
                return nil
            }
            let uuid = (obj["UUID"] as? String) ?? "\(catRaw)-\(times[0])-\(times[1])"
            return SponsorBlockSegment(id: uuid, category: cat, startTimeSeconds: times[0], endTimeSeconds: times[1])
        }
        sponsorCache[videoId] = (Date(), segments)
        return segments
    }

    // MARK: - Metadata & Cover Art Registry (iTunes + MusicBrainz + Cover Art Archive)

    public func fetchMetadataAndCoverArt(title: String, artist: String, album: String?) async -> [AddonMetadataMatch] {
        var matches: [AddonMetadataMatch] = []

        async let itunesResults = fetchITunesMetadata(title: title, artist: artist)
        async let mbResults = fetchMusicBrainzMetadata(title: title, artist: artist, album: album)
        let (itunes, mb) = await (itunesResults, mbResults)
        matches.append(contentsOf: itunes)
        matches.append(contentsOf: mb)
        return matches.sorted { $0.confidence > $1.confidence }
    }

    private func fetchITunesMetadata(title: String, artist: String) async -> [AddonMetadataMatch] {
        guard var comps = URLComponents(string: "https://itunes.apple.com/search") else { return [] }
        comps.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: ["User-Agent": "LastWave-iOS/1.0"], timeout: 8),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }

        return results.compactMap { item in
            guard let t = item["trackName"] as? String, let a = item["artistName"] as? String else { return nil }
            let artStr = (item["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
            let dateStr = item["releaseDate"] as? String
            let year = dateStr.flatMap { Int($0.prefix(4)) }
            let conf = matchConfidence(wantTitle: title, wantArtist: artist, gotTitle: t, gotArtist: a)
            return AddonMetadataMatch(
                title: t,
                artist: a,
                album: item["collectionName"] as? String,
                artworkUrl: artStr.flatMap(URL.init(string:)),
                year: year,
                isrc: nil,
                sourceName: "iTunes",
                confidence: conf
            )
        }
    }

    private func fetchMusicBrainzMetadata(title: String, artist: String, album: String?) async -> [AddonMetadataMatch] {
        let query = "recording:\"\(title)\" AND artist:\"\(artist)\""
        guard var comps = URLComponents(string: "https://musicbrainz.org/ws/2/recording") else { return [] }
        comps.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "fmt", value: "json"),
            URLQueryItem(name: "limit", value: "3")
        ]
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: ["User-Agent": "LastWave-iOS/1.0 (https://github.com/Clash-Projects)"], timeout: 8),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let recordings = root["recordings"] as? [[String: Any]] else { return [] }

        return recordings.compactMap { rec in
            guard let t = rec["title"] as? String else { return nil }
            let credits = rec["artist-credit"] as? [[String: Any]] ?? []
            let artistName = credits.compactMap { $0["name"] as? String }.joined(separator: ", ")
            let releases = rec["releases"] as? [[String: Any]] ?? []
            let release = releases.first
            let releaseId = release?["id"] as? String
            let coverURL = releaseId.flatMap { URL(string: "https://coverartarchive.org/release/\($0)/front-500") }
            let year = (release?["date"] as? String).flatMap { Int($0.prefix(4)) }
            let isrc = (rec["isrcs"] as? [String])?.first
            let conf = matchConfidence(wantTitle: title, wantArtist: artist, gotTitle: t, gotArtist: artistName)
            return AddonMetadataMatch(
                title: t,
                artist: artistName.isEmpty ? artist : artistName,
                album: (release?["title"] as? String) ?? album,
                artworkUrl: coverURL,
                year: year,
                isrc: isrc,
                sourceName: "MusicBrainz",
                confidence: conf
            )
        }
    }

    // MARK: - Lyric Addon Endpoints

    public func enabledLyricAddonURLs() -> [URL] {
        addons.filter { $0.isEnabled && $0.kinds.contains(.lyrics) }.sorted { $0.priority < $1.priority }.map(\.baseURL)
    }

    // MARK: - Helpers

    private func selectBestTrack(_ tracks: [[String: Any]], target: PlayableTrack) -> [String: Any]? {
        let wantDurSec = target.durationMs.map { Double($0) / 1000.0 }
        return tracks.max { lhs, rhs in
            scoreCandidate(lhs, target: target, wantDurSec: wantDurSec) < scoreCandidate(rhs, target: target, wantDurSec: wantDurSec)
        }
    }

    private func scoreCandidate(_ cand: [String: Any], target: PlayableTrack, wantDurSec: Double?) -> Double {
        let t = (cand["title"] as? String) ?? ""
        let a = (cand["artist"] as? String) ?? ""
        var score = matchConfidence(wantTitle: target.title, wantArtist: target.artist, gotTitle: t, gotArtist: a)
        if let wantDurSec, let gotDur = cand["duration"] as? Double, gotDur > 0 {
            let diff = abs(wantDurSec - gotDur)
            if diff <= 5 { score += 0.25 }
            else if diff > 15 { score -= 0.4 }
        }
        let q = ((cand["audioQuality"] as? String) ?? "").uppercased()
        if q.contains("HI_RES") || q.contains("HI-RES") || q.contains("24") {
            score += 0.15
        }
        return score
    }

    private func matchConfidence(wantTitle: String, wantArtist: String, gotTitle: String, gotArtist: String) -> Double {
        let wt = wantTitle.lowercased()
        let gt = gotTitle.lowercased()
        let wa = wantArtist.lowercased()
        let ga = gotArtist.lowercased()
        var score = 0.0
        if wt == gt { score += 0.6 }
        else if gt.contains(wt) || wt.contains(gt) { score += 0.38 }
        if wa == ga { score += 0.4 }
        else if ga.contains(wa) || wa.contains(ga) { score += 0.24 }
        return min(1.0, score)
    }

    private func extractInt(_ dict: [String: Any], keys: [String]) -> Int? {
        for key in keys {
            if let v = dict[key] as? Int { return v }
            if let s = dict[key] as? String, let v = Int(s) { return v }
        }
        return nil
    }

    private func extractDouble(_ dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let v = dict[key] as? Double { return v < 1000 ? v * 1000 : v }
            if let v = dict[key] as? Int { return Double(v < 1000 ? v * 1000 : v) }
            if let s = dict[key] as? String, let v = Double(s) { return v < 1000 ? v * 1000 : v }
        }
        return nil
    }

    private func isDecoyURL(_ url: String) -> Bool {
        let lower = url.lowercased()
        return lower.contains("pranks-cdn") || lower.contains("definatelynagato")
    }

    private func normalizeBaseURL(_ url: URL) -> URL {
        var str = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !str.hasPrefix("http://") && !str.hasPrefix("https://") {
            str = "https://\(str)"
        }
        if let qIdx = str.firstIndex(of: "?") { str = String(str[..<qIdx]) }
        if let hIdx = str.firstIndex(of: "#") { str = String(str[..<hIdx]) }
        for suffix in ["/manifest.json", "/manifest", "/search", "/stream"] where str.hasSuffix(suffix) {
            str = String(str.dropLast(suffix.count))
        }
        while str.hasSuffix("/") { str.removeLast() }
        return URL(string: str) ?? url
    }

    private func persistAddons() {
        guard let data = try? JSONEncoder().encode(addons) else { return }
        AppGroupSync.shared.defaults.set(data, forKey: defaultsKey)
    }
}
