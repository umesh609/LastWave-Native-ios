import AVFoundation
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Resolves muted looping Canvas artwork (Apple Music Motion `.m3u8` / Spotify Canvas `.mp4`)
/// with a 7-day persistent JSON disk cache and extracts/shares a JPEG keyframe via App Group `group.com.lastwave.ios`.
public actor CanvasMediaManager: CanvasMediaManagerProtocol {
    public static let shared = CanvasMediaManager()

    private static let spotifySearchHash = "bc1ca2fcd0ba1013a0fc88e6cc4f190af501851e3dafd3e1ef85840297694428"
    private static let spotifyPathfinder = "https://api-partner.spotify.com/pathfinder/v1/query"
    private static let spotifyCanvasEndpoint = "https://spclient.wg.spotify.com/canvaz-cache/v0/canvases"
    private static let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15"
    private static let maxCacheEntries = 256
    private static let cacheTTLSeconds: TimeInterval = 7 * 24 * 3600
    private static let videoCacheFolderName = "LastWaveCanvasVideos"
    private static let maxVideoCacheBytes: Int64 = 80 * 1024 * 1024
    private static let maxVideoCacheClips = 24
    private static let maxDirectDownloadBytes = 15 * 1024 * 1024
    private static let maxLoopDurationSeconds: Double = 12.0

    private struct DiskEntry: Codable, Sendable {
        let artwork: CanvasArtwork?
        let savedAt: TimeInterval
    }

    private let http: HTTPClient
    private let appGroup: AppGroupSync
    private var cache: [String: DiskEntry] = [:]
    private var diskLoaded = false

    public init(http: HTTPClient = .shared, appGroup: AppGroupSync = .shared) {
        self.http = http
        self.appGroup = appGroup
    }

    private static var cacheFileURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LastWaveCanvasCache.json")
    }

    private static var videoCacheDirectoryURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(videoCacheFolderName, isDirectory: true)
    }

    private static func cacheKey(for trackId: String) -> String {
        String(CryptoHelpers.sha1Hex(trackId).prefix(16))
    }

    private static func videoPaths(for trackId: String, in dir: URL) -> (
        squareVideo: URL,
        tallVideo: URL,
        squarePreview: URL,
        tallPreview: URL
    ) {
        let key = cacheKey(for: trackId)
        return (
            dir.appendingPathComponent("\(key)-sq.mp4"),
            dir.appendingPathComponent("\(key)-tall.mp4"),
            dir.appendingPathComponent("\(key)-sq.jpg"),
            dir.appendingPathComponent("\(key)-tall.jpg")
        )
    }

    private static func existingFile(_ url: URL) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path),
              let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              size > 1_024 else {
            return nil
        }
        return url
    }

    private static func touchModificationDate(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func loadDiskCacheIfNeeded() {
        guard !diskLoaded else { return }
        diskLoaded = true
        guard let url = Self.cacheFileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: DiskEntry].self, from: data) else {
            return
        }
        let now = Date().timeIntervalSince1970
        // Only cache positive hits: a transient miss or offline lookup must not hide Canvas for 7 days.
        cache = decoded.filter { now - $0.value.savedAt < Self.cacheTTLSeconds && $0.value.artwork != nil }
    }

    private func saveDiskCache() {
        guard let url = Self.cacheFileURL,
              let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public func resolveCanvas(for track: PlayableTrack) async -> CanvasArtwork? {
        loadDiskCacheIfNeeded()
        let key = track.id
        let now = Date().timeIntervalSince1970
        if let existing = cache[key],
           now - existing.savedAt < Self.cacheTTLSeconds,
           let artwork = existing.artwork {
            return hydratedWithLocalFiles(artwork, trackId: key)
        }

        let cleanTitle = stripNoise(track.title)
        let cleanArtist = stripNoise(track.artist)
        guard !cleanTitle.isEmpty, !cleanArtist.isEmpty else { return nil }

        let found: CanvasArtwork?
        if await SpotifyAuthService.shared.hasSavedSession() {
            if let spotify = await resolveSpotifyCanvas(title: cleanTitle, artist: cleanArtist) {
                found = spotify
            } else {
                found = await resolveAppleMusicMotion(title: cleanTitle, artist: cleanArtist, album: track.album)
            }
        } else {
            found = await resolveAppleMusicMotion(title: cleanTitle, artist: cleanArtist, album: track.album)
        }

        guard let found else { return nil }

        // Persist remote URLs only (iOS container UUIDs can change across launches).
        if cache.count >= Self.maxCacheEntries {
            let oldestKeys = cache.sorted { $0.value.savedAt < $1.value.savedAt }
                .prefix(max(1, cache.count - Self.maxCacheEntries + 1))
                .map(\.key)
            for k in oldestKeys { cache.removeValue(forKey: k) }
        }
        cache[key] = DiskEntry(artwork: found, savedAt: now)
        saveDiskCache()
        return hydratedWithLocalFiles(found, trackId: key)
    }

    /// Returns a copy of `artwork` pointing at any already-cached local MP4/JPEG files on disk
    /// while preserving the original remote URL inside `fallbackURL`.
    public nonisolated func hydratedWithLocalFiles(_ artwork: CanvasArtwork, trackId: String) -> CanvasArtwork {
        guard let dir = Self.videoCacheDirectoryURL else { return artwork }
        let paths = Self.videoPaths(for: trackId, in: dir)
        let localSq = Self.existingFile(paths.squareVideo)
        let localTall = Self.existingFile(paths.tallVideo)
        let preview = Self.existingFile(paths.squarePreview) ?? Self.existingFile(paths.tallPreview)
        if let localSq { Self.touchModificationDate(localSq) }
        if let localTall { Self.touchModificationDate(localTall) }
        guard localSq != nil || localTall != nil || preview != nil else { return artwork }
        let remoteFallback = artwork.fallbackURL ?? (artwork.videoURL.isFileURL ? nil : artwork.videoURL)
        return CanvasArtwork(
            videoURL: localSq ?? localTall ?? artwork.videoURL,
            fallbackURL: remoteFallback,
            keyframeURL: artwork.keyframeURL,
            tallURL: localTall ?? artwork.tallURL,
            wideURL: artwork.wideURL,
            source: artwork.source,
            localSquareVideoURL: localSq,
            localTallVideoURL: localTall,
            previewImageURL: preview
        )
    }

    /// Downloads/exports muted local MP4 loops (`1:1` square and `3:4` tall) plus matching
    /// first-frame JPEG previews for instant in-app looping and iOS 26 Lock Screen animated artwork.
    public func cacheVideos(from canvas: CanvasArtwork, for trackId: String) async -> CanvasMediaBundle {
        guard let dir = Self.ensureVideoCacheDirectory() else { return CanvasMediaBundle() }
        let paths = Self.videoPaths(for: trackId, in: dir)

        var localSq = Self.existingFile(paths.squareVideo)
        var localTall = Self.existingFile(paths.tallVideo)
        var sqPreview = Self.existingFile(paths.squarePreview)
        var tallPreview = Self.existingFile(paths.tallPreview)

        if let localSq { Self.touchModificationDate(localSq) }
        if let localTall { Self.touchModificationDate(localTall) }

        // Avoid redundant downloads/exports in Low Power Mode when clips aren't already cached.
        if (localSq == nil || localTall == nil) && !ProcessInfo.processInfo.isLowPowerModeEnabled {
            let key = Self.cacheKey(for: trackId)
            let remotePrimary = canvas.fallbackURL ?? (canvas.videoURL.isFileURL ? nil : canvas.videoURL)
            let remoteTall = (canvas.tallURL?.isFileURL == false && canvas.tallURL != remotePrimary) ? canvas.tallURL : nil

            if canvas.source == .spotify, let remoteURL = remotePrimary {
                let rawStaging = dir.appendingPathComponent("\(key)-raw.part.mp4")
                defer { try? FileManager.default.removeItem(at: rawStaging) }
                if await downloadDirectMP4(from: remoteURL, to: rawStaging), !Task.isCancelled {
                    if localTall == nil {
                        let out = await Self.prepareAspectMP4(from: rawStaging, targetAspect: 3.0 / 4.0, targetSize: CGSize(width: 540, height: 720), to: paths.tallVideo)
                        localTall = out ? Self.existingFile(paths.tallVideo) : nil
                    }
                    if localSq == nil, !Task.isCancelled {
                        // Crop directly from rawStaging to avoid upscaling 540x720 -> 720x720 and double re-encoding.
                        let out = await Self.prepareAspectMP4(from: rawStaging, targetAspect: 1.0, targetSize: CGSize(width: 720, height: 720), to: paths.squareVideo)
                        localSq = out ? Self.existingFile(paths.squareVideo) : nil
                    }
                }
            } else if canvas.source == .appleMusic {
                if localSq == nil, let sqURL = remotePrimary, !Task.isCancelled {
                    let chosen = await resolvePreferredHLSVariant(masterURL: sqURL, preferSquare: true)
                    let rawSq = dir.appendingPathComponent("\(key)-sq-raw.part.mp4")
                    defer { try? FileManager.default.removeItem(at: rawSq) }
                    if await exportHLSToMP4(from: chosen, to: rawSq), !Task.isCancelled {
                        let out = await Self.prepareAspectMP4(from: rawSq, targetAspect: 1.0, targetSize: CGSize(width: 720, height: 720), to: paths.squareVideo)
                        localSq = out ? Self.existingFile(paths.squareVideo) : nil
                    }
                }
                if localTall == nil, !Task.isCancelled {
                    if let tallURL = remoteTall {
                        let chosen = await resolvePreferredHLSVariant(masterURL: tallURL, preferSquare: false)
                        let rawTall = dir.appendingPathComponent("\(key)-tall-raw.part.mp4")
                        defer { try? FileManager.default.removeItem(at: rawTall) }
                        if await exportHLSToMP4(from: chosen, to: rawTall), !Task.isCancelled {
                            let out = await Self.prepareAspectMP4(from: rawTall, targetAspect: 3.0 / 4.0, targetSize: CGSize(width: 540, height: 720), to: paths.tallVideo)
                            localTall = out ? Self.existingFile(paths.tallVideo) : nil
                        }
                    } else if let localSq {
                        // Derive a 3:4 center-cropped loop from the cached square clip so Lock Screen 3x4 matches aspect.
                        let out = await Self.prepareAspectMP4(from: localSq, targetAspect: 3.0 / 4.0, targetSize: CGSize(width: 540, height: 720), to: paths.tallVideo)
                        localTall = out ? Self.existingFile(paths.tallVideo) : nil
                    }
                }
                if localSq == nil, let localTall, !Task.isCancelled {
                    let out = await Self.prepareAspectMP4(from: localTall, targetAspect: 1.0, targetSize: CGSize(width: 720, height: 720), to: paths.squareVideo)
                    localSq = out ? Self.existingFile(paths.squareVideo) : nil
                }
            }
        }

        if let localSq, sqPreview == nil, !Task.isCancelled {
            sqPreview = await Self.extractFirstFrameJPEG(from: localSq, maxSize: CGSize(width: 720, height: 720), to: paths.squarePreview)
        }
        if let localTall, tallPreview == nil, !Task.isCancelled {
            tallPreview = await Self.extractFirstFrameJPEG(from: localTall, maxSize: CGSize(width: 540, height: 720), to: paths.tallPreview)
        }

        Self.pruneVideoCacheIfNeeded()

        return CanvasMediaBundle(
            squareVideoURL: localSq,
            tallVideoURL: localTall,
            squarePreviewURL: sqPreview,
            tallPreviewURL: tallPreview
        )
    }

    public func videoCacheStorageBytes() -> Int64 {
        guard let dir = Self.videoCacheDirectoryURL else { return 0 }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total: Int64 = 0
        for url in entries {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func cacheKeyframe(from canvas: CanvasArtwork, for trackId: String) async -> URL? {
        if let keyframeURL = canvas.keyframeURL,
           let resp = try? await http.send(url: keyframeURL, headers: ["User-Agent": Self.browserUA]),
           resp.isSuccess, !resp.data.isEmpty {
            return appGroup.saveCanvasKeyframe(resp.data, fileName: AppGroupKeys.canvasKeyframeFile)
        }

        let asset = AVURLAsset(url: canvas.videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)
        let time = CMTime(seconds: 0.5, preferredTimescale: 600)
        do {
            let (cgImage, _) = try await generator.image(at: time)
            #if canImport(UIKit)
            let image = UIImage(cgImage: cgImage)
            if let jpeg = image.jpegData(compressionQuality: 0.82) {
                return appGroup.saveCanvasKeyframe(jpeg, fileName: AppGroupKeys.canvasKeyframeFile)
            }
            #else
            _ = cgImage
            #endif
        } catch {
            return nil
        }
        _ = trackId
        return nil
    }

    public func clearCache() async {
        cache.removeAll()
        diskLoaded = true
        if let url = Self.cacheFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        if let dir = Self.videoCacheDirectoryURL {
            try? FileManager.default.removeItem(at: dir)
        }
        appGroup.removeCanvasKeyframe(fileName: AppGroupKeys.canvasKeyframeFile)
    }

    // MARK: - Apple Music Motion

    private func resolveAppleMusicMotion(title: String, artist: String, album: String?) async -> CanvasArtwork? {
        let queries: [(term: String, entity: String)] = [
            ("\(artist) \(title)", "song"),
            ("\(artist) \(album ?? title)", "album")
        ]
        for q in queries {
            guard var comps = URLComponents(string: "https://itunes.apple.com/search") else { continue }
            comps.queryItems = [
                URLQueryItem(name: "term", value: q.term),
                URLQueryItem(name: "entity", value: q.entity),
                URLQueryItem(name: "limit", value: "3")
            ]
            guard let searchURL = comps.url,
                  let resp = try? await http.send(url: searchURL, headers: ["User-Agent": "LastWave-iOS/1.0"]),
                  resp.isSuccess,
                  let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let results = root["results"] as? [[String: Any]] else { continue }

            for item in results {
                guard let collStr = item["collectionViewUrl"] as? String,
                      let collURL = URL(string: collStr),
                      let pageResp = try? await http.send(url: collURL, headers: ["User-Agent": Self.browserUA]),
                      pageResp.isSuccess,
                      let html = String(data: pageResp.data, encoding: .utf8) else { continue }
                let m3u8Candidates = allMatches(in: html, pattern: #"https://mvod\.itunes\.apple\.com/[^"'\s]+\.m3u8"#)
                    .prefix(4)
                    .compactMap(URL.init(string:))
                guard let firstURL = m3u8Candidates.first else { continue }

                var squareURL: URL?
                var tallURL: URL?
                for candidate in m3u8Candidates {
                    let lower = candidate.absoluteString.lowercased()
                    if lower.contains("3x4") || lower.contains("tall") || lower.contains("portrait") {
                        tallURL = tallURL ?? candidate
                    } else if lower.contains("1x1") || lower.contains("square") {
                        squareURL = squareURL ?? candidate
                    }
                }
                if squareURL == nil || tallURL == nil {
                    for candidate in m3u8Candidates {
                        if let ratio = await inspectMasterPlaylistAspect(masterURL: candidate) {
                            if (0.90...1.12).contains(ratio), squareURL == nil {
                                squareURL = candidate
                            } else if (0.60...0.85).contains(ratio), tallURL == nil {
                                tallURL = candidate
                            }
                        }
                    }
                }
                let primaryURL = squareURL ?? firstURL
                let secondaryTall = tallURL ?? primaryURL
                let thumb = (item["artworkUrl100"] as? String)?
                    .replacingOccurrences(of: "100x100bb", with: "600x600bb")
                return CanvasArtwork(
                    videoURL: primaryURL,
                    fallbackURL: primaryURL,
                    keyframeURL: thumb.flatMap(URL.init(string:)),
                    tallURL: secondaryTall,
                    wideURL: primaryURL,
                    source: .appleMusic
                )
            }
        }
        return nil
    }

    // MARK: - Spotify Canvas (Pathfinder + client-token + pure-Swift Protobuf wire codec)

    private struct SpotifyTrackMatch: Sendable {
        let id: String
        let keyframeURL: URL?
    }

    private func resolveSpotifyCanvas(title: String, artist: String) async -> CanvasArtwork? {
        let webToken = await SpotifyAuthService.shared.webAccessTokenOrNil()
        let apiToken = await SpotifyAuthService.shared.validAccessTokenOrNil() ?? webToken
        guard let canvasToken = webToken ?? apiToken else { return nil }
        let clientToken = await SpotifyAuthService.shared.webClientToken()

        guard let match = await searchSpotifyTrack(
            apiToken: apiToken ?? canvasToken,
            webToken: canvasToken,
            clientToken: clientToken,
            title: title,
            artist: artist
        ) else {
            return nil
        }
        let trackURI = "spotify:track:\(match.id)"
        if let canvasURL = await fetchSpotifyCanvazURL(token: canvasToken, clientToken: clientToken, trackURI: trackURI) {
            return CanvasArtwork(
                videoURL: canvasURL,
                fallbackURL: canvasURL,
                keyframeURL: match.keyframeURL,
                tallURL: canvasURL,
                source: .spotify
            )
        }
        if let v2URL = await fetchSpotifyCanvasV2(token: canvasToken, clientToken: clientToken, trackURI: trackURI) {
            return CanvasArtwork(
                videoURL: v2URL,
                fallbackURL: v2URL,
                keyframeURL: match.keyframeURL,
                tallURL: v2URL,
                source: .spotify
            )
        }
        return nil
    }

    private func fetchSpotifyCanvasV2(token: String, clientToken: String?, trackURI: String) async -> URL? {
        guard let url = URL(string: "https://api-partner.spotify.com/pathfinder/v2/query") else { return nil }
        let payload: [String: Any] = [
            "variables": ["trackUri": trackURI],
            "operationName": "canvas",
            "extensions": [
                "persistedQuery": [
                    "version": 1,
                    "sha256Hash": "575138ab27cd5c1b3e54da54d0a7cc8d85485402de26340c2145f0f6bb5e7a9f"
                ]
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        var headers: [String: String] = [
            "Authorization": "Bearer \(token)",
            "App-platform": "WebPlayer",
            "Accept": "application/json",
            "Content-Type": "application/json",
            "User-Agent": Self.browserUA
        ]
        if let clientToken, !clientToken.isEmpty {
            headers["Client-Token"] = clientToken
        }
        guard let resp = try? await http.send(url: url, method: "POST", headers: headers, body: body),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let canvas = ((root["data"] as? [String: Any])?["trackUnion"] as? [String: Any])?["canvas"] as? [String: Any],
              let urlStr = canvas["url"] as? String else {
            return nil
        }
        return URL(string: urlStr)
    }

    private func searchSpotifyTrack(
        apiToken: String,
        webToken: String,
        clientToken: String?,
        title: String,
        artist: String
    ) async -> SpotifyTrackMatch? {
        let primaryArtist = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? artist
        // 1. Official Web API search (works with both OAuth PKCE tokens and sp_dc web tokens).
        if let match = await searchSpotifyTrackWebAPI(token: apiToken, title: title, artist: primaryArtist) {
            return match
        }
        // 2. Pathfinder v2, then v1 fallback for web-player tokens.
        for endpoint in ["https://api-partner.spotify.com/pathfinder/v2/query", Self.spotifyPathfinder] {
            if let match = await searchSpotifyTrackPathfinder(
                endpoint: endpoint,
                token: webToken,
                clientToken: clientToken,
                title: title,
                artist: primaryArtist
            ) {
                return match
            }
        }
        return nil
    }

    private func searchSpotifyTrackWebAPI(token: String, title: String, artist: String) async -> SpotifyTrackMatch? {
        guard var comps = URLComponents(string: "https://api.spotify.com/v1/search") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "q", value: "track:\(title) artist:\(artist)"),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: "3")
        ]
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: ["Authorization": "Bearer \(token)"], timeout: 10),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let tracks = root["tracks"] as? [String: Any],
              let items = tracks["items"] as? [[String: Any]],
              !items.isEmpty else {
            return nil
        }

        let targetTitle = title.lowercased()
        let chosen = items.first { item in
            let name = (item["name"] as? String)?.lowercased() ?? ""
            return name == targetTitle || name.contains(targetTitle) || targetTitle.contains(name)
        } ?? items[0]

        guard let id = chosen["id"] as? String, !id.isEmpty else { return nil }
        let images = (chosen["album"] as? [String: Any])?["images"] as? [[String: Any]]
        let keyframe = (images?.first?["url"] as? String).flatMap(URL.init(string:))
        return SpotifyTrackMatch(id: id, keyframeURL: keyframe)
    }

    private func searchSpotifyTrackPathfinder(
        endpoint: String,
        token: String,
        clientToken: String?,
        title: String,
        artist: String
    ) async -> SpotifyTrackMatch? {
        guard let varsData = try? JSONSerialization.data(withJSONObject: [
            "searchTerm": "\(title) \(artist)",
            "offset": 0,
            "limit": 3,
            "numberOfTopResults": 3,
            "includeAudiobooks": false,
            "includePreReleases": false
        ] as [String: Any]),
              let varsStr = String(data: varsData, encoding: .utf8),
              var comps = URLComponents(string: endpoint) else { return nil }

        comps.queryItems = [
            URLQueryItem(name: "operationName", value: "searchTracks"),
            URLQueryItem(name: "variables", value: varsStr),
            URLQueryItem(name: "extensions", value: "{\"persistedQuery\":{\"version\":1,\"sha256Hash\":\"\(Self.spotifySearchHash)\"}}")
        ]
        var headers = [
            "Authorization": "Bearer \(token)",
            "User-Agent": Self.browserUA
        ]
        if let clientToken, !clientToken.isEmpty {
            headers["client-token"] = clientToken
        }
        guard let url = comps.url,
              let resp = try? await http.send(url: url, headers: headers, timeout: 10),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let searchV2 = dataObj["searchV2"] as? [String: Any],
              let tracksV2 = searchV2["tracksV2"] as? [String: Any],
              let items = tracksV2["items"] as? [[String: Any]],
              let first = items.first,
              let item = first["item"] as? [String: Any],
              let tData = item["data"] as? [String: Any] else { return nil }

        let id: String?
        if let rawId = tData["id"] as? String, !rawId.isEmpty {
            id = rawId
        } else if let uri = tData["uri"] as? String {
            let stripped = uri.replacingOccurrences(of: "spotify:track:", with: "")
            id = stripped.isEmpty ? nil : stripped
        } else {
            id = nil
        }
        guard let id else { return nil }
        let sources = ((tData["albumOfTrack"] as? [String: Any])?["coverArt"] as? [String: Any])?["sources"] as? [[String: Any]]
        let keyframe = (sources?.first?["url"] as? String).flatMap(URL.init(string:))
        return SpotifyTrackMatch(id: id, keyframeURL: keyframe)
    }

    private func fetchSpotifyCanvazURL(token: String, clientToken: String?, trackURI: String) async -> URL? {
        guard let url = URL(string: Self.spotifyCanvasEndpoint) else { return nil }
        let uriBytes = Data(trackURI.utf8)
        var trackMsg = Data([0x0A])
        trackMsg.append(encodeVarint(uriBytes.count))
        trackMsg.append(uriBytes)

        var reqMsg = Data([0x0A])
        reqMsg.append(encodeVarint(trackMsg.count))
        reqMsg.append(trackMsg)

        let baseHeaders = [
            "Authorization": "Bearer \(token)",
            "Content-Type": "application/x-protobuf",
            "Accept": "application/protobuf",
            "User-Agent": "Spotify/9.0.34.593 iOS/18.4 (iPhone15,3)"
        ]
        var attempts: [[String: String]] = []
        if let clientToken, !clientToken.isEmpty {
            var withClient = baseHeaders
            withClient["client-token"] = clientToken
            attempts.append(withClient)
        }
        attempts.append(baseHeaders)

        for headers in attempts {
            guard let resp = try? await http.send(
                url: url,
                method: "POST",
                headers: headers,
                body: reqMsg,
                timeout: 12
            ) else { continue }
            if resp.isSuccess {
                if let decoded = Self.decodeSpotifyCanvazURL(from: resp.data) {
                    return decoded
                }
                if let rawText = String(data: resp.data, encoding: .isoLatin1),
                   let match = firstMatch(in: rawText, pattern: #"https://canvaz\.scdn\.co/[^"\s\x00-\x1F]+\.mp4"#),
                   let fallbackURL = URL(string: match) {
                    return fallbackURL
                }
                return nil
            }
            if ![400, 401, 403].contains(resp.statusCode) {
                return nil
            }
        }
        return nil
    }

    /// Decodes `EntityCanvazResponse { repeated Canvaz canvases = 1; }` where
    /// `Canvaz { string url = 2; Type type = 3; }` (`0=IMAGE, 1=VIDEO, 2=VIDEO_LOOPING, 3=VIDEO_LOOPING_RANDOM, 4=GIF`).
    private nonisolated static func decodeSpotifyCanvazURL(from data: Data) -> URL? {
        let bytes = Array(data)
        var candidates: [(url: URL, rank: Int)] = []
        var offset = 0

        while let (field, wire, next) = readProtoTag(bytes, from: offset) {
            offset = next
            if field == 1 && wire == 2 {
                guard let (len, start) = readProtoVarint(bytes, from: offset) else { break }
                let end = start + Int(len)
                guard end <= bytes.count else { break }
                offset = end

                var sub = start
                var urlStr: String?
                var mediaType: UInt64 = 2 // Default to looping video if omitted.
                while sub < end, let (sf, sw, sn) = readProtoTag(bytes, from: sub) {
                    sub = sn
                    if sf == 2 && sw == 2 {
                        guard let (slen, sstart) = readProtoVarint(bytes, from: sub),
                              sstart + Int(slen) <= end else { break }
                        urlStr = String(bytes: bytes[sstart..<(sstart + Int(slen))], encoding: .utf8)
                        sub = sstart + Int(slen)
                    } else if (sf == 3 || sf == 4) && sw == 0 {
                        guard let (val, snext) = readProtoVarint(bytes, from: sub) else { break }
                        mediaType = val
                        sub = snext
                    } else {
                        guard let skipped = skipProtoField(bytes, wireType: sw, from: sub, limit: end) else { break }
                        sub = skipped
                    }
                }
                let lowerExt = urlStr.flatMap(URL.init(string:))?.pathExtension.lowercased() ?? ""
                let isImageURL = ["jpg", "jpeg", "png", "webp"].contains(lowerExt)
                if let urlStr,
                   let parsed = URL(string: urlStr),
                   parsed.scheme == "https",
                   !isImageURL,
                   mediaType != 0 {
                    let rank: Int
                    switch mediaType {
                    case 2: rank = 0 // VIDEO_LOOPING
                    case 3: rank = 1 // VIDEO_LOOPING_RANDOM
                    case 1: rank = 2 // VIDEO
                    case 4: rank = 3 // GIF
                    default: rank = 4
                    }
                    candidates.append((parsed, rank))
                }
            } else {
                guard let skipped = skipProtoField(bytes, wireType: wire, from: offset, limit: bytes.count) else { break }
                offset = skipped
            }
        }
        return candidates.min(by: { $0.rank < $1.rank })?.url
    }

    private nonisolated static func readProtoVarint(_ bytes: [UInt8], from start: Int) -> (UInt64, Int)? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var idx = start
        while idx < bytes.count && shift < 64 {
            let b = bytes[idx]
            idx += 1
            result |= UInt64(b & 0x7F) << shift
            if (b & 0x80) == 0 { return (result, idx) }
            shift += 7
        }
        return nil
    }

    private nonisolated static func readProtoTag(_ bytes: [UInt8], from start: Int) -> (field: UInt64, wire: UInt64, next: Int)? {
        guard start < bytes.count, let (tag, next) = readProtoVarint(bytes, from: start) else { return nil }
        return (tag >> 3, tag & 0x07, next)
    }

    private nonisolated static func skipProtoField(_ bytes: [UInt8], wireType: UInt64, from start: Int, limit: Int) -> Int? {
        switch wireType {
        case 0:
            return readProtoVarint(bytes, from: start).map(\.1)
        case 1:
            return (start + 8 <= limit) ? start + 8 : nil
        case 2:
            guard let (len, next) = readProtoVarint(bytes, from: start),
                  next + Int(len) <= limit else { return nil }
            return next + Int(len)
        case 5:
            return (start + 4 <= limit) ? start + 4 : nil
        default:
            return nil
        }
    }

    private func encodeVarint(_ value: Int) -> Data {
        var n = UInt64(value)
        var bytes = Data()
        while n >= 0x80 {
            bytes.append(UInt8((n & 0x7F) | 0x80))
            n >>= 7
        }
        bytes.append(UInt8(n))
        return bytes
    }

    private func stripNoise(_ raw: String) -> String {
        let pattern = #"\((?:official|lyric|video|audio|music video|visuali[sz]er|hd|4k|from)[^)]*\)|\[[^\]]*\]"#
        let cleaned = raw.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw : cleaned
    }

    // MARK: - Local MP4 Export & Cache Helpers

    private func downloadDirectMP4(from url: URL, to destination: URL) async -> Bool {
        guard let resp = try? await http.send(url: url, headers: ["User-Agent": Self.browserUA], timeout: 25),
              resp.isSuccess,
              resp.data.count > 1_024,
              resp.data.count <= Self.maxDirectDownloadBytes else {
            return false
        }
        do {
            try resp.data.write(to: destination, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func inspectMasterPlaylistAspect(masterURL: URL) async -> Double? {
        guard let resp = try? await http.send(url: masterURL, headers: ["User-Agent": Self.browserUA], timeout: 10),
              resp.isSuccess,
              let text = String(data: resp.data, encoding: .utf8) else {
            return nil
        }
        let variants = Self.parseHLSVariants(from: text, baseURL: masterURL)
        guard let sample = variants.first else { return nil }
        return Double(sample.width) / Double(max(1, sample.height))
    }

    private func resolvePreferredHLSVariant(masterURL: URL, preferSquare: Bool) async -> URL {
        guard let resp = try? await http.send(url: masterURL, headers: ["User-Agent": Self.browserUA], timeout: 10),
              resp.isSuccess,
              let text = String(data: resp.data, encoding: .utf8) else {
            return masterURL
        }
        let variants = Self.parseHLSVariants(from: text, baseURL: masterURL)
        guard !variants.isEmpty else { return masterURL }
        let targetAspect = preferSquare ? 1.0 : (3.0 / 4.0)
        let scored = variants.sorted { lhs, rhs in
            let lAspectDiff = abs((Double(lhs.width) / Double(max(1, lhs.height))) - targetAspect)
            let rAspectDiff = abs((Double(rhs.width) / Double(max(1, rhs.height))) - targetAspect)
            if abs(lAspectDiff - rAspectDiff) > 0.08 {
                return lAspectDiff < rAspectDiff
            }
            let lFits = lhs.width <= 1080
            let rFits = rhs.width <= 1080
            if lFits != rFits { return lFits }
            return abs(lhs.width - 720) < abs(rhs.width - 720)
        }
        return scored.first?.url ?? masterURL
    }

    private struct HLSVariant: Sendable {
        let url: URL
        let width: Int
        let height: Int
    }

    private nonisolated static func parseHLSVariants(from playlist: String, baseURL: URL) -> [HLSVariant] {
        let lines = playlist.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var variants: [HLSVariant] = []
        var pendingSize: (Int, Int)?
        let resRegex = try? NSRegularExpression(pattern: #"RESOLUTION=(\d+)x(\d+)"#, options: [.caseInsensitive])
        for line in lines {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                if let resRegex,
                   let match = resRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let wRange = Range(match.range(at: 1), in: line),
                   let hRange = Range(match.range(at: 2), in: line),
                   let w = Int(line[wRange]),
                   let h = Int(line[hRange]), w > 0, h > 0 {
                    pendingSize = (w, h)
                } else {
                    pendingSize = nil
                }
            } else if !line.isEmpty, !line.hasPrefix("#"), let size = pendingSize {
                if let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    variants.append(HLSVariant(url: resolved, width: size.0, height: size.1))
                }
                pendingSize = nil
            }
        }
        return variants
    }

    private struct HLSByteRange: Sendable {
        let length: Int
        let offset: Int
    }

    private struct HLSFMP4Segment: Sendable {
        let url: URL
        let byteRange: HLSByteRange?
        let duration: Double
    }

    private struct HLSFMP4Playlist: Sendable {
        let mapSegment: HLSFMP4Segment
        let mediaSegments: [HLSFMP4Segment]
    }

    private func exportHLSToMP4(from sourceURL: URL, to destination: URL) async -> Bool {
        if await downloadFMP4Playlist(from: sourceURL, to: destination) {
            return true
        }
        guard !Task.isCancelled else { return false }
        // Fallback for progressive streams or OS versions that support direct HLS export.
        let asset = AVURLAsset(url: sourceURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            return false
        }
        session.shouldOptimizeForNetworkUse = true
        try? FileManager.default.removeItem(at: destination)
        do {
            try await session.export(to: destination, as: .mp4)
            return Self.existingFile(destination) != nil
        } catch {
            try? FileManager.default.removeItem(at: destination)
            return false
        }
    }

    /// Downloads Apple Music Motion fragmented MP4 (fMP4) HLS playlists (`#EXT-X-MAP` +
    /// `.mp4`/`.m4s` segments or `#EXT-X-BYTERANGE` slices) into a single local MP4 file that
    /// `AVURLAsset` / `AVAssetExportSession` can cleanly remux and center-crop offline.
    private func downloadFMP4Playlist(from playlistURL: URL, to destination: URL) async -> Bool {
        guard let resp = try? await http.send(url: playlistURL, headers: ["User-Agent": Self.browserUA], timeout: 15),
              resp.isSuccess,
              let text = String(data: resp.data, encoding: .utf8),
              let parsed = Self.parseHLSFMP4Playlist(from: text, baseURL: playlistURL),
              !parsed.mediaSegments.isEmpty else {
            return false
        }

        var output = Data()
        var totalDuration = 0.0
        var appendedSegments = 0

        guard let initData = await fetchHLSSegment(parsed.mapSegment) else { return false }
        output.append(initData)

        for seg in parsed.mediaSegments {
            guard !Task.isCancelled else { return false }
            if totalDuration >= Self.maxLoopDurationSeconds && appendedSegments > 0 { break }
            guard let chunk = await fetchHLSSegment(seg) else { return false }
            if output.count + chunk.count > Self.maxDirectDownloadBytes { break }
            output.append(chunk)
            appendedSegments += 1
            totalDuration += max(0, seg.duration)
        }

        guard !Task.isCancelled, appendedSegments > 0, output.count > 1_024 else { return false }
        do {
            try output.write(to: destination, options: .atomic)
            return Self.existingFile(destination) != nil
        } catch {
            try? FileManager.default.removeItem(at: destination)
            return false
        }
    }

    private func fetchHLSSegment(_ segment: HLSFMP4Segment) async -> Data? {
        var headers = ["User-Agent": Self.browserUA]
        if let br = segment.byteRange, br.length > 0, br.offset >= 0 {
            let end = br.offset + br.length - 1
            headers["Range"] = "bytes=\(br.offset)-\(end)"
        }
        guard let resp = try? await http.send(url: segment.url, headers: headers, timeout: 20),
              resp.isSuccess,
              !resp.data.isEmpty else {
            return nil
        }
        if let br = segment.byteRange, br.length > 0 {
            // If a server ignores Range and returns HTTP 200 with the full file, slice safely.
            if resp.statusCode == 200, resp.data.count >= br.offset + br.length {
                let start = resp.data.startIndex + br.offset
                return Data(resp.data[start..<(start + br.length)])
            }
            if resp.data.count > Self.maxDirectDownloadBytes {
                return nil
            }
        }
        return resp.data
    }

    private nonisolated static func parseHLSFMP4Playlist(from playlist: String, baseURL: URL) -> HLSFMP4Playlist? {
        let lines = playlist.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var mapSegment: HLSFMP4Segment?
        var mediaSegments: [HLSFMP4Segment] = []
        var pendingDuration: Double = 0
        var pendingByteRange: HLSByteRange?
        var lastOffsetByURL: [URL: Int] = [:]

        let uriRegex = try? NSRegularExpression(pattern: #"URI="([^"]+)""#, options: [.caseInsensitive])
        let mapRangeRegex = try? NSRegularExpression(pattern: #"BYTERANGE="(\d+)(?:@(\d+))?""#, options: [.caseInsensitive])
        let segRangeRegex = try? NSRegularExpression(pattern: #"^#EXT-X-BYTERANGE:(\d+)(?:@(\d+))?$"#, options: [.caseInsensitive])

        for line in lines {
            if line.hasPrefix("#EXT-X-MAP:") {
                guard let uriRegex,
                      let uriMatch = uriRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let uRange = Range(uriMatch.range(at: 1), in: line),
                      let resolved = URL(string: String(line[uRange]), relativeTo: baseURL)?.absoluteURL else {
                    continue
                }
                var byteRange: HLSByteRange?
                if let mapRangeRegex,
                   let rMatch = mapRangeRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let lenRange = Range(rMatch.range(at: 1), in: line),
                   let len = Int(line[lenRange]), len > 0 {
                    let offset: Int
                    if rMatch.range(at: 2).location != NSNotFound,
                       let offRange = Range(rMatch.range(at: 2), in: line),
                       let parsedOff = Int(line[offRange]), parsedOff >= 0 {
                        offset = parsedOff
                    } else {
                        offset = 0
                    }
                    byteRange = HLSByteRange(length: len, offset: offset)
                    lastOffsetByURL[resolved] = offset + len
                }
                mapSegment = HLSFMP4Segment(url: resolved, byteRange: byteRange, duration: 0)
            } else if line.hasPrefix("#EXTINF:") {
                let raw = line.dropFirst("#EXTINF:".count).split(separator: ",").first ?? ""
                pendingDuration = Double(raw.trimmingCharacters(in: .whitespaces)) ?? 0
            } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                if let segRangeRegex,
                   let rMatch = segRangeRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let lenRange = Range(rMatch.range(at: 1), in: line),
                   let len = Int(line[lenRange]), len > 0 {
                    let offset: Int
                    if rMatch.range(at: 2).location != NSNotFound,
                       let offRange = Range(rMatch.range(at: 2), in: line),
                       let parsedOff = Int(line[offRange]), parsedOff >= 0 {
                        offset = parsedOff
                    } else {
                        offset = -1
                    }
                    pendingByteRange = HLSByteRange(length: len, offset: offset)
                }
            } else if !line.isEmpty, !line.hasPrefix("#") {
                guard let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL else {
                    pendingDuration = 0
                    pendingByteRange = nil
                    continue
                }
                var finalRange: HLSByteRange?
                if let br = pendingByteRange {
                    let resolvedOffset = br.offset >= 0 ? br.offset : (lastOffsetByURL[resolved] ?? 0)
                    finalRange = HLSByteRange(length: br.length, offset: resolvedOffset)
                    lastOffsetByURL[resolved] = resolvedOffset + br.length
                }
                // Only collect fMP4/fragmented containers when #EXT-X-MAP is present (skip .ts/.aac).
                let ext = resolved.pathExtension.lowercased()
                if ext == "mp4" || ext == "m4s" || ext == "cmfv" || ext == "m4v" || finalRange != nil {
                    mediaSegments.append(HLSFMP4Segment(url: resolved, byteRange: finalRange, duration: pendingDuration))
                }
                pendingDuration = 0
                pendingByteRange = nil
            }
        }

        guard let mapSegment, !mediaSegments.isEmpty else { return nil }
        return HLSFMP4Playlist(mapSegment: mapSegment, mediaSegments: mediaSegments)
    }

    private nonisolated static func prepareAspectMP4(
        from sourceURL: URL,
        targetAspect: Double,
        targetSize: CGSize,
        to destination: URL
    ) async -> Bool {
        let fm = FileManager.default
        let staging = destination.deletingPathExtension().appendingPathExtension("part.mp4")
        try? fm.removeItem(at: staging)
        defer { try? fm.removeItem(at: staging) }

        let asset = AVURLAsset(url: sourceURL)
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
              let naturalSize = try? await videoTrack.load(.naturalSize),
              let preferredTransform = try? await videoTrack.load(.preferredTransform),
              let rawDuration = try? await asset.load(.duration),
              rawDuration.isValid, rawDuration.seconds > 0.1 else {
            return false
        }

        let transformed = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let orientedW = abs(transformed.width)
        let orientedH = abs(transformed.height)
        guard orientedW > 1, orientedH > 1 else { return false }

        let clipSeconds = min(rawDuration.seconds, maxLoopDurationSeconds)
        let timeRange = CMTimeRange(
            start: .zero,
            duration: CMTime(seconds: clipSeconds, preferredTimescale: 600)
        )

        // Video-only composition guarantees silent/muted loops for Lock Screen & Canvas.
        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return false
        }
        do {
            try compVideo.insertTimeRange(timeRange, of: videoTrack, at: .zero)
        } catch {
            return false
        }

        let sourceAspect = Double(orientedW / orientedH)
        let aspectMatches = abs(sourceAspect - targetAspect) <= 0.06

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            return false
        }
        session.shouldOptimizeForNetworkUse = true

        if aspectMatches {
            compVideo.preferredTransform = preferredTransform
        } else {
            let scale = max(targetSize.width / orientedW, targetSize.height / orientedH)
            let dx = (targetSize.width - orientedW * scale) * 0.5
            let dy = (targetSize.height - orientedH * scale) * 0.5
            let normalizedTransform = preferredTransform
                .concatenating(CGAffineTransform(translationX: -transformed.minX, y: -transformed.minY))
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: dx, y: dy))

            let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideo)
            layerInstruction.setTransform(normalizedTransform, at: .zero)

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = timeRange
            instruction.layerInstructions = [layerInstruction]

            let videoComp = AVMutableVideoComposition()
            videoComp.renderSize = targetSize
            videoComp.frameDuration = CMTime(value: 1, timescale: 30)
            videoComp.instructions = [instruction]
            session.videoComposition = videoComp
        }

        do {
            try await session.export(to: staging, as: .mp4)
            guard existingFile(staging) != nil else { return false }
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: staging, to: destination)
            return true
        } catch {
            return false
        }
    }

    private nonisolated static func extractFirstFrameJPEG(from videoURL: URL, maxSize: CGSize, to destination: URL) async -> URL? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maxSize
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)
        do {
            let (cgImage, _) = try await generator.image(at: .zero)
            #if canImport(UIKit)
            let image = UIImage(cgImage: cgImage)
            if let jpeg = image.jpegData(compressionQuality: 0.85) {
                try jpeg.write(to: destination, options: .atomic)
                return existingFile(destination)
            }
            #else
            _ = cgImage
            #endif
        } catch {
            return nil
        }
        return nil
    }

    private nonisolated static func ensureVideoCacheDirectory() -> URL? {
        guard let dir = videoCacheDirectoryURL else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private nonisolated static func pruneVideoCacheIfNeeded() {
        guard let dir = videoCacheDirectoryURL else { return }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        // Remove stale staging files first.
        for url in urls where url.lastPathComponent.contains(".part.") {
            try? fm.removeItem(at: url)
        }

        let videoEntries = urls.filter { $0.pathExtension.lowercased() == "mp4" && !$0.lastPathComponent.contains(".part.") }
            .compactMap { url -> (url: URL, size: Int64, date: Date)? in
                guard let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
                return (url, Int64(vals.fileSize ?? 0), vals.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.date < $1.date }

        var totalBytes = videoEntries.reduce(Int64(0)) { $0 + $1.size }
        var remainingCount = videoEntries.count
        for entry in videoEntries {
            if totalBytes <= maxVideoCacheBytes && remainingCount <= maxVideoCacheClips { break }
            try? fm.removeItem(at: entry.url)
            let pairedJPG = entry.url.deletingPathExtension().appendingPathExtension("jpg")
            try? fm.removeItem(at: pairedJPG)
            totalBytes -= entry.size
            remainingCount -= 1
        }
    }

    private func firstMatch(in text: String, pattern: String) -> String? {
        allMatches(in: text, pattern: pattern).first
    }

    private func allMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var seen = Set<String>()
        var results: [String] = []
        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            let value = String(text[range])
            if seen.insert(value).inserted {
                results.append(value)
            }
        }
        return results
    }
}
