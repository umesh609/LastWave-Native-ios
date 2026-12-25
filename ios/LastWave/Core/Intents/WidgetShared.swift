import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

public enum AppGroupKeys {
    public static let suiteName = "group.com.lastwave.ios"
    public static let widgetSnapshot = "widget.snapshot.v1"
    public static let canvasKeyframeFile = "canvas_keyframe.jpg"
    public static let deviceLayoutProfile = "onboarding.device_layout.v1"
    public static let pendingIntentCommand = "intent.pending_command.v1"
}

public enum PendingIntentCommand: String, Codable, Sendable {
    case playPause
    case nextTrack
    case previousTrack
    case toggleFavorite
    case toggleMusicHaptics
}

public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public let trackId: String?
    public let title: String
    public let artist: String
    public let artworkUrl: String?
    public let keyframeRelativePath: String?
    public let isPlaying: Bool
    public let isFavorite: Bool
    public let isHapticsEnabled: Bool
    public let positionMs: Int64
    public let durationMs: Int64
    public let qualityBadge: String?
    public let updatedAt: Date

    public static let empty = WidgetSnapshot(
        trackId: nil,
        title: "Not Playing",
        artist: "LastWave",
        artworkUrl: nil,
        keyframeRelativePath: nil,
        isPlaying: false,
        isFavorite: false,
        isHapticsEnabled: false,
        positionMs: 0,
        durationMs: 0,
        qualityBadge: nil,
        updatedAt: Date()
    )

    public init(
        trackId: String?,
        title: String,
        artist: String,
        artworkUrl: String?,
        keyframeRelativePath: String?,
        isPlaying: Bool,
        isFavorite: Bool,
        isHapticsEnabled: Bool,
        positionMs: Int64,
        durationMs: Int64,
        qualityBadge: String?,
        updatedAt: Date = Date()
    ) {
        self.trackId = trackId
        self.title = title
        self.artist = artist
        self.artworkUrl = artworkUrl
        self.keyframeRelativePath = keyframeRelativePath
        self.isPlaying = isPlaying
        self.isFavorite = isFavorite
        self.isHapticsEnabled = isHapticsEnabled
        self.positionMs = positionMs
        self.durationMs = durationMs
        self.qualityBadge = qualityBadge
        self.updatedAt = updatedAt
    }
}

public final class AppGroupSync: Sendable {
    public static let shared = AppGroupSync()

    public init() {}

    public var defaults: UserDefaults {
        UserDefaults(suiteName: AppGroupKeys.suiteName) ?? .standard
    }

    public var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroupKeys.suiteName)
    }

    public func saveSnapshot(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: AppGroupKeys.widgetSnapshot)
        reloadWidgets()
    }

    public func loadSnapshot() -> WidgetSnapshot {
        guard let data = defaults.data(forKey: AppGroupKeys.widgetSnapshot),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    public func saveCanvasKeyframe(_ imageData: Data, fileName: String = AppGroupKeys.canvasKeyframeFile) -> URL? {
        let baseURL = containerURL ?? FileManager.default.temporaryDirectory
        let destination = baseURL.appendingPathComponent(fileName)
        do {
            try imageData.write(to: destination, options: .atomic)
            return destination
        } catch {
            return nil
        }
    }

    public func canvasKeyframeURL(fileName: String = AppGroupKeys.canvasKeyframeFile) -> URL? {
        let baseURL = containerURL ?? FileManager.default.temporaryDirectory
        let candidate = baseURL.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    public func removeCanvasKeyframe(fileName: String = AppGroupKeys.canvasKeyframeFile) {
        let baseURL = containerURL ?? FileManager.default.temporaryDirectory
        let candidate = baseURL.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: candidate)
    }

    public func enqueueIntentCommand(_ command: PendingIntentCommand) {
        defaults.set(command.rawValue, forKey: AppGroupKeys.pendingIntentCommand)
        defaults.synchronize()
    }

    public func consumePendingIntentCommand() -> PendingIntentCommand? {
        guard let raw = defaults.string(forKey: AppGroupKeys.pendingIntentCommand) else { return nil }
        defaults.removeObject(forKey: AppGroupKeys.pendingIntentCommand)
        return PendingIntentCommand(rawValue: raw)
    }

    public func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
