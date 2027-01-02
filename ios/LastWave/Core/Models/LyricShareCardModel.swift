import Foundation

public struct LyricShareCardPayload: Sendable, Equatable, Codable {
    public let trackTitle: String
    public let artist: String
    public let album: String?
    public let lines: [String]
    public let artworkURLString: String?
    public let localArtworkPath: String?
    public let timestampSeconds: Double
    public let createdAt: Date

    public init(
        trackTitle: String,
        artist: String,
        album: String? = nil,
        lines: [String],
        artworkURLString: String? = nil,
        localArtworkPath: String? = nil,
        timestampSeconds: Double = 0,
        createdAt: Date = Date()
    ) {
        self.trackTitle = trackTitle
        self.artist = artist
        self.album = album
        self.lines = Array(lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(6))
        self.artworkURLString = artworkURLString
        self.localArtworkPath = localArtworkPath
        self.timestampSeconds = max(0, timestampSeconds.isFinite ? timestampSeconds : 0)
        self.createdAt = createdAt
    }

    public var plainTextSummary: String {
        let quote = lines.joined(separator: "\n")
        return "\"\(quote)\"\n— \(trackTitle) · \(artist)"
    }

    public static func make(
        track: PlayableTrack,
        lyrics: [LyricLine],
        selectedIndices: [Int],
        positionMs: Int64,
        localArtworkPath: String? = AppGroupSync.shared.widgetArtworkURL()?.path
    ) -> LyricShareCardPayload {
        let validLines = selectedIndices.sorted().compactMap { idx -> String? in
            lyrics.indices.contains(idx) ? lyrics[idx].text : nil
        }
        return LyricShareCardPayload(
            trackTitle: track.title,
            artist: track.artist,
            album: track.album,
            lines: validLines,
            artworkURLString: track.artworkUrl,
            localArtworkPath: localArtworkPath,
            timestampSeconds: Double(max(0, positionMs)) / 1000.0
        )
    }
}