import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

#if canImport(ActivityKit)
public struct MusicLiveActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public let trackTitle: String
        public let artist: String
        public let albumArtPath: String?
        public let isPlaying: Bool
        public let elapsedSeconds: Double
        public let durationSeconds: Double
        public let updatedAt: Date
        public let activeGuestBundleID: String?
        public let isPreview: Bool

        public init(
            trackTitle: String,
            artist: String,
            albumArtPath: String? = nil,
            isPlaying: Bool,
            elapsedSeconds: Double,
            durationSeconds: Double,
            updatedAt: Date = Date(),
            activeGuestBundleID: String? = nil,
            isPreview: Bool = false
        ) {
            self.trackTitle = trackTitle
            self.artist = artist
            self.albumArtPath = albumArtPath
            self.isPlaying = isPlaying
            self.elapsedSeconds = max(0, elapsedSeconds.isFinite ? elapsedSeconds : 0)
            self.durationSeconds = max(0, durationSeconds.isFinite ? durationSeconds : 0)
            self.updatedAt = updatedAt
            self.activeGuestBundleID = activeGuestBundleID
            self.isPreview = isPreview
        }

        public init(state: LivePlaybackState, isPreview: Bool = false) {
            self.init(
                trackTitle: state.trackTitle,
                artist: state.artist,
                albumArtPath: state.albumArtPath,
                isPlaying: state.isPlaying,
                elapsedSeconds: state.elapsedSeconds,
                durationSeconds: state.durationSeconds,
                updatedAt: state.updatedAt,
                activeGuestBundleID: state.activeGuestBundleID,
                isPreview: isPreview
            )
        }

        public func projectedElapsed(at date: Date) -> Double {
            let extra = isPlaying ? max(0, date.timeIntervalSince(updatedAt)) : 0
            let total = elapsedSeconds + extra
            guard durationSeconds > 0 else { return max(0, total) }
            return min(durationSeconds, max(0, total))
        }

        public func normalizedProgress(at date: Date) -> Double {
            guard durationSeconds > 0 else { return 0 }
            return min(1.0, max(0.0, projectedElapsed(at: date) / durationSeconds))
        }
    }

    public let sourceAppName: String
    public let sessionID: String

    public init(sourceAppName: String = "LastWave", sessionID: String = "main") {
        self.sourceAppName = sourceAppName
        self.sessionID = sessionID
    }
}
#endif