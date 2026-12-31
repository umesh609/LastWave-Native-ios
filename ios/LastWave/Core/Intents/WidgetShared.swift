import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

public enum AppGroupKeys {
    public static let suiteName = "group.com.lastwave.ios"
    public static let widgetSnapshot = "widget.snapshot.v1"
    public static let widgetSnapshotFile = "widget_snapshot.json"
    public static let canvasKeyframeFile = "canvas_keyframe.jpg"
    public static let widgetArtworkFile = "widget_artwork.jpg"
    public static let deviceLayoutProfile = "onboarding.device_layout.v1"
    public static let pendingIntentCommand = "intent.pending_command.v1"
    public static let pendingIntentCommands = "intent.pending_commands.v1"
    public static let pendingIntentCommandsFile = "lastwave_pending_command.json"
    public static let dynamicIslandConfig = "lastwave.dynamic_island.v1"
    public static let darwinIntentNotification = "com.lastwave.ios.intentCommand.darwin"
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
    public let guestBundleName: String?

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
        updatedAt: Date(),
        guestBundleName: nil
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
        updatedAt: Date = Date(),
        guestBundleName: String? = nil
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
        self.guestBundleName = guestBundleName
    }

    public func withUpdatedState(
        isPlaying: Bool? = nil,
        isFavorite: Bool? = nil,
        isHapticsEnabled: Bool? = nil,
        positionMs: Int64? = nil,
        updatedAt: Date = Date(),
        guestBundleName: String? = nil
    ) -> WidgetSnapshot {
        WidgetSnapshot(
            trackId: trackId,
            title: title,
            artist: artist,
            artworkUrl: artworkUrl,
            keyframeRelativePath: keyframeRelativePath,
            isPlaying: isPlaying ?? self.isPlaying,
            isFavorite: isFavorite ?? self.isFavorite,
            isHapticsEnabled: isHapticsEnabled ?? self.isHapticsEnabled,
            positionMs: positionMs ?? self.positionMs,
            durationMs: durationMs,
            qualityBadge: qualityBadge,
            updatedAt: updatedAt,
            guestBundleName: guestBundleName
        )
    }
}

public final class AppGroupSync: Sendable {
    public static let shared = AppGroupSync()

    private struct ResolvedGroup: Sendable {
        let suiteName: String
        let containerURL: URL?
    }

    private static let resolved: ResolvedGroup = resolveActiveGroup()

    public init() {}

    public var activeSuiteName: String {
        Self.resolved.suiteName
    }

    public var isUsingSharedContainer: Bool {
        Self.resolved.containerURL != nil
    }

    public var defaults: UserDefaults {
        UserDefaults(suiteName: Self.resolved.suiteName) ?? .standard
    }

    public var containerURL: URL? {
        Self.resolved.containerURL
    }

    public func saveSnapshot(_ snapshot: WidgetSnapshot) {
        let effectiveSnapshot: WidgetSnapshot
        if snapshot.guestBundleName == nil,
           ProcessInfo.processInfo.environment["LC_HOME_PATH"] != nil {
            effectiveSnapshot = WidgetSnapshot(
                trackId: snapshot.trackId,
                title: snapshot.title,
                artist: snapshot.artist,
                artworkUrl: snapshot.artworkUrl,
                keyframeRelativePath: snapshot.keyframeRelativePath,
                isPlaying: snapshot.isPlaying,
                isFavorite: snapshot.isFavorite,
                isHapticsEnabled: snapshot.isHapticsEnabled,
                positionMs: snapshot.positionMs,
                durationMs: snapshot.durationMs,
                qualityBadge: snapshot.qualityBadge,
                updatedAt: snapshot.updatedAt,
                guestBundleName: Bundle.main.bundleURL.lastPathComponent
            )
        } else {
            effectiveSnapshot = snapshot
        }
        guard let data = try? JSONEncoder().encode(effectiveSnapshot) else { return }
        if let baseURL = containerURL {
            let fileURL = baseURL.appendingPathComponent(AppGroupKeys.widgetSnapshotFile)
            try? data.write(to: fileURL, options: .atomic)
        }
        defaults.set(data, forKey: AppGroupKeys.widgetSnapshot)
        defaults.synchronize()
        reloadWidgets()
    }

    public func loadSnapshot() -> WidgetSnapshot {
        if let baseURL = containerURL {
            let fileURL = baseURL.appendingPathComponent(AppGroupKeys.widgetSnapshotFile)
            if let fileData = try? Data(contentsOf: fileURL),
               let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: fileData) {
                return snapshot
            }
        }
        guard let data = defaults.data(forKey: AppGroupKeys.widgetSnapshot),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    private static func resolveActiveGroup() -> ResolvedGroup {
        let fm = FileManager.default
        var candidates: [String] = []
        if let explicit = Bundle.main.object(forInfoDictionaryKey: "LastWaveAppGroup") as? String, !explicit.isEmpty {
            candidates.append(explicit)
        }
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates.append(contentsOf: altGroups.filter { !$0.isEmpty })
        }
        candidates.append(AppGroupKeys.suiteName)
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            let baseId: String
            if bundleId.lowercased().hasSuffix(".widgets") {
                baseId = String(bundleId.dropLast(".widgets".count))
            } else {
                baseId = bundleId
            }
            candidates.append("group.\(baseId)")
            let parts = baseId.split(separator: ".")
            if let tail = parts.last, parts.count >= 4 {
                candidates.append("group.com.lastwave.ios.\(tail)")
                candidates.append("group.\(tail).com.lastwave.ios")
            }
        }
        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate).inserted {
            if let url = fm.containerURL(forSecurityApplicationGroupIdentifier: candidate) {
                return ResolvedGroup(suiteName: candidate, containerURL: url)
            }
        }
        return ResolvedGroup(suiteName: AppGroupKeys.suiteName, containerURL: nil)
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

    @discardableResult
    public func saveWidgetArtwork(_ imageData: Data, fileName: String = AppGroupKeys.widgetArtworkFile) -> URL? {
        let baseURL = containerURL ?? FileManager.default.temporaryDirectory
        let destination = baseURL.appendingPathComponent(fileName)
        do {
            try imageData.write(to: destination, options: .atomic)
            return destination
        } catch {
            return nil
        }
    }

    public func widgetArtworkURL(fileName: String = AppGroupKeys.widgetArtworkFile) -> URL? {
        let baseURL = containerURL ?? FileManager.default.temporaryDirectory
        let candidate = baseURL.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    public func removeWidgetArtwork(fileName: String = AppGroupKeys.widgetArtworkFile) {
        let baseURL = containerURL ?? FileManager.default.temporaryDirectory
        let candidate = baseURL.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: candidate)
    }

    public func enqueueIntentCommand(_ command: PendingIntentCommand) {
        if let baseURL = containerURL {
            let fileURL = baseURL.appendingPathComponent(AppGroupKeys.pendingIntentCommandsFile)
            var fileQueue: [String] = []
            if let existing = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode([String].self, from: existing) {
                fileQueue = decoded
            }
            fileQueue.append(command.rawValue)
            if fileQueue.count > 16 {
                fileQueue.removeFirst(fileQueue.count - 16)
            }
            if let encoded = try? JSONEncoder().encode(fileQueue) {
                try? encoded.write(to: fileURL, options: .atomic)
            }
        }
        var queue = defaults.stringArray(forKey: AppGroupKeys.pendingIntentCommands) ?? []
        queue.append(command.rawValue)
        if queue.count > 16 {
            queue.removeFirst(queue.count - 16)
        }
        defaults.set(queue, forKey: AppGroupKeys.pendingIntentCommands)
        defaults.set(command.rawValue, forKey: AppGroupKeys.pendingIntentCommand)
        defaults.synchronize()
    }

    public func consumePendingIntentCommands() -> [PendingIntentCommand] {
        var results: [PendingIntentCommand] = []
        if let baseURL = containerURL {
            let fileURL = baseURL.appendingPathComponent(AppGroupKeys.pendingIntentCommandsFile)
            if let data = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode([String].self, from: data) {
                try? FileManager.default.removeItem(at: fileURL)
                results.append(contentsOf: decoded.compactMap(PendingIntentCommand.init(rawValue:)))
            }
        }
        if let queue = defaults.stringArray(forKey: AppGroupKeys.pendingIntentCommands), !queue.isEmpty {
            defaults.removeObject(forKey: AppGroupKeys.pendingIntentCommands)
            defaults.removeObject(forKey: AppGroupKeys.pendingIntentCommand)
            results.append(contentsOf: queue.compactMap(PendingIntentCommand.init(rawValue:)))
        } else if let raw = defaults.string(forKey: AppGroupKeys.pendingIntentCommand) {
            defaults.removeObject(forKey: AppGroupKeys.pendingIntentCommand)
            if let cmd = PendingIntentCommand(rawValue: raw) {
                results.append(cmd)
            }
        }
        return results
    }

    public func consumePendingIntentCommand() -> PendingIntentCommand? {
        var pending = consumePendingIntentCommands()
        guard !pending.isEmpty else { return nil }
        let first = pending.removeFirst()
        if !pending.isEmpty {
            defaults.set(pending.map(\.rawValue), forKey: AppGroupKeys.pendingIntentCommands)
        }
        return first
    }

    public func applyOptimisticIntentToSnapshot(_ command: PendingIntentCommand) {
        let current = loadSnapshot()
        guard current.trackId != nil else { return }
        switch command {
        case .playPause:
            let now = Date()
            let projectedPos: Int64
            if current.isPlaying, current.durationMs > 0 {
                let elapsedMs = Int64(max(0, now.timeIntervalSince(current.updatedAt) * 1000))
                projectedPos = min(current.durationMs, current.positionMs + elapsedMs)
            } else {
                projectedPos = current.positionMs
            }
            saveSnapshot(current.withUpdatedState(isPlaying: !current.isPlaying, positionMs: projectedPos, updatedAt: now))
        case .toggleFavorite:
            saveSnapshot(current.withUpdatedState(isFavorite: !current.isFavorite))
        case .toggleMusicHaptics:
            saveSnapshot(current.withUpdatedState(isHapticsEnabled: !current.isHapticsEnabled))
        case .nextTrack, .previousTrack:
            break
        }
    }

    public func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}