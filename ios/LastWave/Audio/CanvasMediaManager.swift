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
        if let existing = cache[key], now - existing.savedAt < Self.cacheTTLSeconds {
            return existing.artwork
        }

        let cleanTitle = stripNoise(track.title)
        let cleanArtist = stripNoise(track.artist)
        guard !cleanTitle.isEmpty, !cleanArtist.isEmpty else { return nil }

        let found: CanvasArtwork?
        if let apple = await resolveAppleMusicMotion(title: cleanTitle, artist: cleanArtist, album: track.album) {
            found = apple
        } else {
            found = await resolveSpotifyCanvas(title: cleanTitle, artist: cleanArtist)
        }

        guard let found else { return nil }

        if cache.count >= Self.maxCacheEntries {
            let oldestKeys = cache.sorted { $0.value.savedAt < $1.value.savedAt }
                .prefix(max(1, cache.count - Self.maxCacheEntries + 1))
                .map(\.key)
            for k in oldestKeys { cache.removeValue(forKey: k) }
        }
        cache[key] = DiskEntry(artwork: found, savedAt: now)
        saveDiskCache()
        return found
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
                      let html = String(data: pageResp.data, encoding: .utf8),
                      let m3u8 = firstMatch(in: html, pattern: #"https://mvod\.itunes\.apple\.com/[^"'\s]+\.m3u8"#),
                      let videoURL = URL(string: m3u8) else { continue }
                let thumb = (item["artworkUrl100"] as? String)?
                    .replacingOccurrences(of: "100x100bb", with: "600x600bb")
                return CanvasArtwork(
                    videoURL: videoURL,
                    fallbackURL: nil,
                    keyframeURL: thumb.flatMap(URL.init(string:)),
                    tallURL: videoURL,
                    wideURL: videoURL,
                    source: .appleMusic
                )
            }
        }
        return nil
    }

    // MARK: - Spotify Canvas (Pathfinder + client-token + pure-Swift Protobuf wire codec)

    private func resolveSpotifyCanvas(title: String, artist: String) async -> CanvasArtwork? {
        guard let token = await SpotifyAuthService.shared.validAccessTokenOrNil() else { return nil }
        let clientToken = await SpotifyAuthService.shared.webClientToken()
        guard let trackId = await searchSpotifyTrackId(token: token, clientToken: clientToken, title: title, artist: artist) else {
            return nil
        }
        let trackURI = "spotify:track:\(trackId)"
        if let canvasURL = await fetchSpotifyCanvazURL(token: token, clientToken: clientToken, trackURI: trackURI) {
            return CanvasArtwork(videoURL: canvasURL, tallURL: canvasURL, source: .spotify)
        }
        if let v2URL = await fetchSpotifyCanvasV2(token: token, clientToken: clientToken, trackURI: trackURI) {
            return CanvasArtwork(videoURL: v2URL, tallURL: v2URL, source: .spotify)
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

    private func searchSpotifyTrackId(token: String, clientToken: String?, title: String, artist: String) async -> String? {
        let primaryArtist = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? artist
        guard let varsData = try? JSONSerialization.data(withJSONObject: [
            "searchTerm": "\(title) \(primaryArtist)",
            "offset": 0,
            "limit": 3,
            "numberOfTopResults": 3,
            "includeAudiobooks": false,
            "includePreReleases": false
        ] as [String: Any]),
              let varsStr = String(data: varsData, encoding: .utf8),
              var comps = URLComponents(string: Self.spotifyPathfinder) else { return nil }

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
              let resp = try? await http.send(url: url, headers: headers),
              resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let searchV2 = dataObj["searchV2"] as? [String: Any],
              let tracksV2 = searchV2["tracksV2"] as? [String: Any],
              let items = tracksV2["items"] as? [[String: Any]],
              let first = items.first,
              let item = first["item"] as? [String: Any],
              let tData = item["data"] as? [String: Any] else { return nil }

        if let id = tData["id"] as? String, !id.isEmpty { return id }
        if let uri = tData["uri"] as? String {
            return uri.replacingOccurrences(of: "spotify:track:", with: "")
        }
        return nil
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

        var headers = [
            "Authorization": "Bearer \(token)",
            "Content-Type": "application/x-protobuf",
            "Accept": "application/protobuf",
            "User-Agent": "Spotify/9.0.34.593 iOS/18.4 (iPhone15,3)"
        ]
        if let clientToken, !clientToken.isEmpty {
            headers["client-token"] = clientToken
        }
        guard let resp = try? await http.send(
            url: url,
            method: "POST",
            headers: headers,
            body: reqMsg
        ), resp.isSuccess else { return nil }

        guard let rawText = String(data: resp.data, encoding: .isoLatin1),
              let match = firstMatch(in: rawText, pattern: #"https://canvaz\.scdn\.co/[^"\s\x00-\x1F]+\.mp4"#) else {
            return nil
        }
        return URL(string: match)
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

    private func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else {
            return nil
        }
        return String(text[range])
    }
}
