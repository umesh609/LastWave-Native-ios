import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

public enum DynamicIslandMode: String, Codable, Sendable, CaseIterable, Equatable, Hashable, Identifiable {
    case inAppOverlay
    case systemLiveActivity
    case both

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .inAppOverlay: return "In-App Island"
        case .systemLiveActivity: return "System Dynamic Island"
        case .both: return "Both"
        }
    }

    public var detail: String {
        switch self {
        case .inAppOverlay: return "Floating pill inside LastWave (works everywhere, including LiveContainer)."
        case .systemLiveActivity: return "iOS Live Activity on Dynamic Island & Lock Screen (requires signed app)."
        case .both: return "Uses system Live Activity when available plus the in-app island."
        }
    }
}

public enum DynamicIslandStyle: String, Codable, Sendable, CaseIterable, Equatable, Hashable, Identifiable {
    case minimal
    case waveform
    case albumTint
    case compactPill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .minimal: return "Minimal"
        case .waveform: return "Waveform"
        case .albumTint: return "Album Tint"
        case .compactPill: return "Compact Pill"
        }
    }
}

public struct DynamicIslandConfig: Codable, Sendable, Equatable, Hashable {
    public var isEnabled: Bool
    public var mode: DynamicIslandMode
    public var style: DynamicIslandStyle
    public var showProgressBar: Bool
    public var showQualityBadge: Bool
    public var showLyricsSnippet: Bool
    public var showControls: Bool

    public static let `default` = DynamicIslandConfig(
        isEnabled: false,
        mode: .systemLiveActivity,
        style: .waveform,
        showProgressBar: true,
        showQualityBadge: true,
        showLyricsSnippet: false,
        showControls: true
    )

    public init(
        isEnabled: Bool = false,
        mode: DynamicIslandMode = .systemLiveActivity,
        style: DynamicIslandStyle = .waveform,
        showProgressBar: Bool = true,
        showQualityBadge: Bool = true,
        showLyricsSnippet: Bool = false,
        showControls: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.mode = mode
        self.style = style
        self.showProgressBar = showProgressBar
        self.showQualityBadge = showQualityBadge
        self.showLyricsSnippet = showLyricsSnippet
        self.showControls = showControls
    }
}

#if canImport(ActivityKit)
public struct LastWaveNowPlayingAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public let trackId: String
        public let title: String
        public let artist: String
        public let qualityBadge: String?
        public let isPlaying: Bool
        public let isFavorite: Bool
        public let isHapticsEnabled: Bool
        public let positionMs: Int64
        public let durationMs: Int64
        public let updatedAt: Date
        public let lyricLine: String?
        public let hasArtwork: Bool
        public let styleRaw: String
        public let showProgressBar: Bool
        public let showQualityBadge: Bool
        public let showLyricsSnippet: Bool
        public let showControls: Bool

        public var style: DynamicIslandStyle {
            DynamicIslandStyle(rawValue: styleRaw) ?? .waveform
        }

        public init(
            trackId: String,
            title: String,
            artist: String,
            qualityBadge: String?,
            isPlaying: Bool,
            isFavorite: Bool,
            isHapticsEnabled: Bool,
            positionMs: Int64,
            durationMs: Int64,
            updatedAt: Date = Date(),
            lyricLine: String? = nil,
            hasArtwork: Bool = false,
            style: DynamicIslandStyle = .waveform,
            showProgressBar: Bool = true,
            showQualityBadge: Bool = true,
            showLyricsSnippet: Bool = false,
            showControls: Bool = true
        ) {
            self.trackId = trackId
            self.title = title
            self.artist = artist
            self.qualityBadge = qualityBadge
            self.isPlaying = isPlaying
            self.isFavorite = isFavorite
            self.isHapticsEnabled = isHapticsEnabled
            self.positionMs = positionMs
            self.durationMs = durationMs
            self.updatedAt = updatedAt
            self.lyricLine = lyricLine
            self.hasArtwork = hasArtwork
            self.styleRaw = style.rawValue
            self.showProgressBar = showProgressBar
            self.showQualityBadge = showQualityBadge
            self.showLyricsSnippet = showLyricsSnippet
            self.showControls = showControls
        }
    }

    public let sessionId: String

    public init(sessionId: String = "main") {
        self.sessionId = sessionId
    }
}
#endif