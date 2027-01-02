import CoreFoundation
import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

public enum LivePlaybackKeys {
    public static let stateFile = "live_playback_state.json"
    public static let defaultsKey = "live.playback_state.v1"
    public static let switchGuestFile = "live_switch_guest.json"
    public static let switchGuestDefaultsKey = "live.switch_guest_bundle_id.v1"
    public static let jumpQueueFile = "live_jump_queue.json"
    public static let jumpQueueDefaultsKey = "live.jump_queue_index.v1"
    public static let lastDarwinNotifyKey = "live.last_darwin_notify.v1"
    public static let darwinNotification = "com.lastwave.ios.livePlaybackState.darwin"
    public static let preferCustomDynamicIsland = "preferCustomDynamicIsland"
    public static let liveNowPlayingWidgetKind = "com.lastwave.ios.liveNowPlaying"
    public static let allWidgetKinds = [
        "com.lastwave.ios.liveNowPlaying",
        "com.lastwave.ios.homeWidget",
        "com.lastwave.ios.karaokeWidget",
        "com.lastwave.ios.lockWidget"
    ]
}

public struct MiniQueueItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let artist: String
    public let durationSeconds: Double
    public let artworkUrl: String?
    public let index: Int

    public init(
        id: String,
        title: String,
        artist: String,
        durationSeconds: Double,
        artworkUrl: String? = nil,
        index: Int
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.durationSeconds = max(0, durationSeconds.isFinite ? durationSeconds : 0)
        self.artworkUrl = artworkUrl
        self.index = index
    }
}

public struct GuestSourceInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let displayName: String
    public let bundleName: String

    public init(id: String, displayName: String, bundleName: String) {
        self.id = id
        self.displayName = displayName
        self.bundleName = bundleName
    }
}

public struct WidgetBridgeDiagnostics: Codable, Sendable, Equatable {
    public let resolvedAppGroup: String?
    public let containerPath: String?
    public let snapshotAgeSeconds: Double?
    public let activeGuestBundleID: String?
    public let isUniversalSource: Bool
    public let lastDarwinNotifyDate: Date?
    public let stateFileExists: Bool
    public let artworkFileExists: Bool
    public let tweakBridgeActive: Bool

    public init(
        resolvedAppGroup: String?,
        containerPath: String?,
        snapshotAgeSeconds: Double?,
        activeGuestBundleID: String?,
        isUniversalSource: Bool,
        lastDarwinNotifyDate: Date?,
        stateFileExists: Bool,
        artworkFileExists: Bool,
        tweakBridgeActive: Bool
    ) {
        self.resolvedAppGroup = resolvedAppGroup
        self.containerPath = containerPath
        self.snapshotAgeSeconds = snapshotAgeSeconds
        self.activeGuestBundleID = activeGuestBundleID
        self.isUniversalSource = isUniversalSource
        self.lastDarwinNotifyDate = lastDarwinNotifyDate
        self.stateFileExists = stateFileExists
        self.artworkFileExists = artworkFileExists
        self.tweakBridgeActive = tweakBridgeActive
    }
}

public struct LivePlaybackState: Codable, Sendable, Equatable {
    public let trackTitle: String
    public let artist: String
    public let albumArtPath: String?
    public let isPlaying: Bool
    public let elapsedSeconds: Double
    public let durationSeconds: Double
    public let updatedAt: Date
    public let activeGuestBundleID: String?
    public let upNext: [MiniQueueItem]?
    public let availableGuests: [GuestSourceInfo]?
    public let sleepEndDate: Date?
    public let sleepAtEndOfTrack: Bool?
    public let playbackSpeed: Double?

    public static let idle = LivePlaybackState(
        trackTitle: "Not Playing",
        artist: "LastWave",
        albumArtPath: nil,
        isPlaying: false,
        elapsedSeconds: 0,
        durationSeconds: 0,
        updatedAt: Date(),
        activeGuestBundleID: nil
    )

    public static let previewSample = LivePlaybackState(
        trackTitle: "Midnight Signals",
        artist: "Dynamic Island Preview",
        albumArtPath: nil,
        isPlaying: true,
        elapsedSeconds: 74,
        durationSeconds: 218,
        updatedAt: Date(),
        activeGuestBundleID: Bundle.main.bundleIdentifier,
        upNext: [
            MiniQueueItem(id: "preview-1", title: "Neon Harbor", artist: "Synth Collective", durationSeconds: 204, index: 1),
            MiniQueueItem(id: "preview-2", title: "Glass Horizon", artist: "Nightwave", durationSeconds: 188, index: 2)
        ],
        playbackSpeed: 1.0
    )

    public init(
        trackTitle: String,
        artist: String,
        albumArtPath: String? = nil,
        isPlaying: Bool,
        elapsedSeconds: Double,
        durationSeconds: Double,
        updatedAt: Date = Date(),
        activeGuestBundleID: String? = nil,
        upNext: [MiniQueueItem]? = nil,
        availableGuests: [GuestSourceInfo]? = nil,
        sleepEndDate: Date? = nil,
        sleepAtEndOfTrack: Bool? = nil,
        playbackSpeed: Double? = nil
    ) {
        self.trackTitle = trackTitle
        self.artist = artist
        self.albumArtPath = albumArtPath
        self.isPlaying = isPlaying
        self.elapsedSeconds = max(0, elapsedSeconds.isFinite ? elapsedSeconds : 0)
        self.durationSeconds = max(0, durationSeconds.isFinite ? durationSeconds : 0)
        self.updatedAt = updatedAt
        self.activeGuestBundleID = activeGuestBundleID
        self.upNext = upNext
        self.availableGuests = availableGuests
        self.sleepEndDate = sleepEndDate
        self.sleepAtEndOfTrack = sleepAtEndOfTrack
        self.playbackSpeed = playbackSpeed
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

    public func withUpdated(
        isPlaying: Bool? = nil,
        elapsedSeconds: Double? = nil,
        updatedAt: Date = Date(),
        activeGuestBundleID: String?? = nil,
        sleepEndDate: Date?? = nil,
        sleepAtEndOfTrack: Bool?? = nil,
        playbackSpeed: Double?? = nil
    ) -> LivePlaybackState {
        let nextGuest = activeGuestBundleID ?? self.activeGuestBundleID
        let nextSleep = sleepEndDate ?? self.sleepEndDate
        let nextSleepEnd = sleepAtEndOfTrack ?? self.sleepAtEndOfTrack
        let nextSpeed = playbackSpeed ?? self.playbackSpeed
        return LivePlaybackState(
            trackTitle: trackTitle,
            artist: artist,
            albumArtPath: albumArtPath,
            isPlaying: isPlaying ?? self.isPlaying,
            elapsedSeconds: elapsedSeconds ?? self.elapsedSeconds,
            durationSeconds: durationSeconds,
            updatedAt: updatedAt,
            activeGuestBundleID: nextGuest,
            upNext: upNext,
            availableGuests: availableGuests,
            sleepEndDate: nextSleep,
            sleepAtEndOfTrack: nextSleepEnd,
            playbackSpeed: nextSpeed
        )
    }

    public static func from(snapshot: WidgetSnapshot, artworkPath: String?) -> LivePlaybackState {
        let durationSec = max(0, Double(snapshot.durationMs) / 1000.0)
        let elapsedSec = max(0, Double(snapshot.positionMs) / 1000.0)
        let safeElapsed = durationSec > 0 ? min(elapsedSec, durationSec) : elapsedSec
        return LivePlaybackState(
            trackTitle: snapshot.title,
            artist: snapshot.artist,
            albumArtPath: artworkPath,
            isPlaying: snapshot.isPlaying,
            elapsedSeconds: safeElapsed,
            durationSeconds: durationSec,
            updatedAt: snapshot.updatedAt,
            activeGuestBundleID: snapshot.guestBundleName
        )
    }
}

private final class LivePlaybackObserverBox: @unchecked Sendable {
    static let shared = LivePlaybackObserverBox()
    private let lock = NSLock()
    private var isRegistered = false
    private var callback: (@MainActor @Sendable (LivePlaybackState) -> Void)?

    func setCallback(_ cb: @escaping @MainActor @Sendable (LivePlaybackState) -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        callback = cb
        if isRegistered { return false }
        isRegistered = true
        return true
    }

    func getCallback() -> (@MainActor @Sendable (LivePlaybackState) -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        return callback
    }
}

private func livePlaybackDarwinCallback(
    _ center: CFNotificationCenter?,
    _ observer: UnsafeMutableRawPointer?,
    _ name: CFNotificationName?,
    _ object: UnsafeRawPointer?,
    _ userInfo: CFDictionary?
) {
    Task { @MainActor in
        guard let cb = LivePlaybackObserverBox.shared.getCallback() else { return }
        cb(LivePlaybackStateStore.shared.load())
    }
}

public final class LivePlaybackStateStore: Sendable {
    public static let shared = LivePlaybackStateStore()

    public init() {}

    public func load() -> LivePlaybackState {
        let sync = AppGroupSync.shared
        var stored: LivePlaybackState?
        if let baseURL = sync.containerURL {
            let fileURL = baseURL.appendingPathComponent(LivePlaybackKeys.stateFile)
            if let data = try? Data(contentsOf: fileURL),
               let state = try? JSONDecoder().decode(LivePlaybackState.self, from: data) {
                stored = state
            }
        }
        let snapshot = sync.loadSnapshot()
        let bridged: LivePlaybackState?
        if snapshot.trackId != nil {
            let artPath = sync.widgetArtworkURL()?.path ?? sync.canvasKeyframeURL()?.path
            bridged = LivePlaybackState.from(snapshot: snapshot, artworkPath: artPath)
        } else {
            bridged = nil
        }
        if let stored, let bridged {
            return bridged.updatedAt > stored.updatedAt ? bridged : stored
        }
        if let stored { return stored }
        if let bridged { return bridged }
        if let data = sync.defaults.data(forKey: LivePlaybackKeys.defaultsKey),
           let state = try? JSONDecoder().decode(LivePlaybackState.self, from: data) {
            return state
        }
        return .idle
    }

    public func save(
        _ state: LivePlaybackState,
        postDarwin: Bool = true,
        reloadTimelines: Bool = true
    ) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        let sync = AppGroupSync.shared
        if let baseURL = sync.containerURL {
            try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
            let fileURL = baseURL.appendingPathComponent(LivePlaybackKeys.stateFile)
            try? data.write(to: fileURL, options: .atomic)
        }
        sync.defaults.set(data, forKey: LivePlaybackKeys.defaultsKey)
        sync.defaults.synchronize()

        if postDarwin {
            postStateChangedNotification()
        }
        if reloadTimelines {
            reloadMediaWidgetTimelines()
        }
    }

    public func enqueueGuestSwitch(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let sync = AppGroupSync.shared
        if let baseURL = sync.containerURL {
            try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
            let fileURL = baseURL.appendingPathComponent(LivePlaybackKeys.switchGuestFile)
            try? Data(trimmed.utf8).write(to: fileURL, options: .atomic)
        }
        sync.defaults.set(trimmed, forKey: LivePlaybackKeys.switchGuestDefaultsKey)
        sync.defaults.synchronize()

        let updated = load().withUpdated(activeGuestBundleID: trimmed)
        save(updated, postDarwin: true, reloadTimelines: true)
    }

    public func consumePendingGuestBundleID() -> String? {
        let sync = AppGroupSync.shared
        if let baseURL = sync.containerURL {
            let fileURL = baseURL.appendingPathComponent(LivePlaybackKeys.switchGuestFile)
            if let data = try? Data(contentsOf: fileURL),
               let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
                sync.defaults.removeObject(forKey: LivePlaybackKeys.switchGuestDefaultsKey)
                return value
            }
        }
        if let value = sync.defaults.string(forKey: LivePlaybackKeys.switchGuestDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !value.isEmpty {
            sync.defaults.removeObject(forKey: LivePlaybackKeys.switchGuestDefaultsKey)
            return value
        }
        return nil
    }

    public func enqueueJumpQueueIndex(_ index: Int) {
        guard index >= 0 else { return }
        let sync = AppGroupSync.shared
        let raw = "\(index)"
        if let baseURL = sync.containerURL {
            try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
            let fileURL = baseURL.appendingPathComponent(LivePlaybackKeys.jumpQueueFile)
            try? Data(raw.utf8).write(to: fileURL, options: .atomic)
        }
        sync.defaults.set(index, forKey: LivePlaybackKeys.jumpQueueDefaultsKey)
        sync.defaults.synchronize()
    }

    public func consumePendingJumpQueueIndex() -> Int? {
        let sync = AppGroupSync.shared
        if let baseURL = sync.containerURL {
            let fileURL = baseURL.appendingPathComponent(LivePlaybackKeys.jumpQueueFile)
            if let data = try? Data(contentsOf: fileURL),
               let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               let idx = Int(text), idx >= 0 {
                try? FileManager.default.removeItem(at: fileURL)
                sync.defaults.removeObject(forKey: LivePlaybackKeys.jumpQueueDefaultsKey)
                return idx
            }
        }
        if sync.defaults.object(forKey: LivePlaybackKeys.jumpQueueDefaultsKey) != nil {
            let idx = sync.defaults.integer(forKey: LivePlaybackKeys.jumpQueueDefaultsKey)
            sync.defaults.removeObject(forKey: LivePlaybackKeys.jumpQueueDefaultsKey)
            return idx >= 0 ? idx : nil
        }
        return nil
    }

    public func diagnostics() -> WidgetBridgeDiagnostics {
        let sync = AppGroupSync.shared
        let fm = FileManager.default
        let baseURL = sync.containerURL
        let stateExists = baseURL.map { fm.fileExists(atPath: $0.appendingPathComponent(LivePlaybackKeys.stateFile).path) } ?? false
        let artworkExists = sync.widgetArtworkURL() != nil || sync.canvasKeyframeURL() != nil
        let current = load()
        let age: Double? = current.trackTitle == "Not Playing" && current.durationSeconds == 0
            ? nil
            : max(0, Date().timeIntervalSince(current.updatedAt))
        let lastNotify = sync.defaults.object(forKey: LivePlaybackKeys.lastDarwinNotifyKey) as? Date
        let isUniversal = baseURL?.lastPathComponent == "universal.nowplaying"
        return WidgetBridgeDiagnostics(
            resolvedAppGroup: sync.isUsingSharedContainer ? sync.activeSuiteName : nil,
            containerPath: baseURL?.path,
            snapshotAgeSeconds: age,
            activeGuestBundleID: current.activeGuestBundleID,
            isUniversalSource: isUniversal,
            lastDarwinNotifyDate: lastNotify,
            stateFileExists: stateExists,
            artworkFileExists: artworkExists,
            tweakBridgeActive: isUniversal && (baseURL.map { fm.fileExists(atPath: $0.appendingPathComponent(AppGroupKeys.widgetSnapshotFile).path) } ?? false)
        )
    }

    public func registerDarwinObserver(onChange: @escaping @MainActor @Sendable (LivePlaybackState) -> Void) {
        guard LivePlaybackObserverBox.shared.setCallback(onChange) else { return }
        let name = CFNotificationName(LivePlaybackKeys.darwinNotification as CFString)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            nil,
            livePlaybackDarwinCallback,
            name.rawValue,
            nil,
            .deliverImmediately
        )
    }

    public func postStateChangedNotification() {
        AppGroupSync.shared.defaults.set(Date(), forKey: LivePlaybackKeys.lastDarwinNotifyKey)
        let name = CFNotificationName(LivePlaybackKeys.darwinNotification as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            name,
            nil,
            nil,
            true
        )
    }

    public func reloadMediaWidgetTimelines() {
        #if canImport(WidgetKit)
        for kind in LivePlaybackKeys.allWidgetKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
        #endif
    }
}