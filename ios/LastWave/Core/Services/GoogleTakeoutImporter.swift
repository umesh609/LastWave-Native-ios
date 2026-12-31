import Foundation

public struct TakeoutHistoryItem: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(videoId)|\(Int64(playedAt.timeIntervalSince1970))" }
    public let videoId: String
    public let title: String
    public let artist: String
    public let playedAt: Date
    public let sourceURL: String
    public let header: String

    public init(
        videoId: String,
        title: String,
        artist: String,
        playedAt: Date,
        sourceURL: String,
        header: String
    ) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.playedAt = playedAt
        self.sourceURL = sourceURL
        self.header = header
    }

    public func toPlayableTrack() -> PlayableTrack {
        PlayableTrack(
            title: title,
            artist: artist,
            videoId: videoId,
            mediaType: .song
        )
    }
}

public enum GoogleTakeoutImporter {
    public static func parseWatchHistory(
        fileURL: URL,
        excludedVideoIds: Set<String> = []
    ) throws -> [TakeoutHistoryItem] {
        let data = try Data(contentsOf: fileURL)
        return try parseWatchHistory(data: data, excludedVideoIds: excludedVideoIds)
    }

    public static func parseWatchHistory(
        data: Data,
        excludedVideoIds: Set<String> = []
    ) throws -> [TakeoutHistoryItem] {
        guard let rawEntries = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw LastWaveError.decodingFailure("Invalid Google Takeout watch-history.json format.")
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoStd = ISO8601DateFormatter()
        isoStd.formatOptions = [.withInternetDateTime]

        var items: [TakeoutHistoryItem] = []
        var seenKeys = Set<String>()

        for entry in rawEntries {
            let header = (entry["header"] as? String) ?? ""
            let titleUrl = (entry["titleUrl"] as? String) ?? ""
            let isMusicHeader = header.localizedCaseInsensitiveCompare("YouTube Music") == .orderedSame
            let isMusicURL = titleUrl.lowercased().contains("music.youtube.com")
            guard isMusicHeader || isMusicURL else { continue }
            guard let videoId = extractVideoId(from: titleUrl), !videoId.isEmpty else { continue }
            guard !excludedVideoIds.contains(videoId) else { continue }

            let rawTitle = ((entry["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty,
                  !rawTitle.hasPrefix("Watched a video that has been removed"),
                  rawTitle.lowercased() != "watched" else { continue }

            let cleanTitle = stripWatchedPrefix(rawTitle)
            guard !cleanTitle.isEmpty else { continue }

            let artist = extractArtist(from: entry["subtitles"])
            let timeString = (entry["time"] as? String) ?? ""
            let playedAt = isoFrac.date(from: timeString) ?? isoStd.date(from: timeString) ?? Date(timeIntervalSince1970: 0)

            let dedupeKey = "\(videoId)|\(Int64(playedAt.timeIntervalSince1970))"
            guard seenKeys.insert(dedupeKey).inserted else { continue }

            items.append(TakeoutHistoryItem(
                videoId: videoId,
                title: cleanTitle,
                artist: artist,
                playedAt: playedAt,
                sourceURL: titleUrl,
                header: header.isEmpty ? "YouTube Music" : header
            ))
        }

        items.sort { $0.playedAt > $1.playedAt }
        return items
    }

    private static func stripWatchedPrefix(_ raw: String) -> String {
        for prefix in ["Watched ", "Listened to "] {
            if raw.hasPrefix(prefix) {
                return String(raw.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return raw
    }

    private static func extractVideoId(from rawURL: String) -> String? {
        guard let comps = URLComponents(string: rawURL) else { return nil }
        if let v = comps.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty {
            return v
        }
        return nil
    }

    private static func extractArtist(from subtitles: Any?) -> String {
        guard let list = subtitles as? [[String: Any]],
              let firstName = list.first?["name"] as? String else {
            return "Unknown Artist"
        }
        let cleaned = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasSuffix(" - Topic") {
            return String(cleaned.dropLast(" - Topic".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned.isEmpty ? "Unknown Artist" : cleaned
    }
}