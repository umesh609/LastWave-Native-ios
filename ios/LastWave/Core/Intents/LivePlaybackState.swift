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

public struct LivePlaybackState: Codable, Sendable, Equatable {
    public let trackTitle: String
    public let artist: String
    public let albumArtPath: String?
    public let isPlaying: Bool
    public let elapsedSeconds: Double
    public let durationSeconds: Double
    public let updatedAt: Date
    public let activeGuestBundleID: String?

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
        activeGuestBundleID: Bundle.main.bundleIdentifier
    )

    public init(
        trackTitle: String,
        artist: String,
        albumArtPath: String? = nil,
        isPlaying: Bool,
        elapsedSeconds: Double,
        durationSeconds: Double,
        updatedAt: Date = Date(),
        activeGuestBundleID: String? = nil
    ) {
        self.trackTitle = trackTitle
        self.artist = artist
        self.albumArtPath = albumArtPath
        self.isPlaying = isPlaying
        self.elapsedSeconds = max(0, elapsedSeconds.isFinite ? elapsedSeconds : 0)
        self.durationSeconds = max(0, durationSeconds.isFinite ? durationSeconds : 0)
        self.updatedAt = updatedAt
        self.activeGuestBundleID = activeGuestBundleID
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
        activeGuestBundleID: String?? = nil
    ) -> LivePlaybackState {
        let nextGuest: String?
        if let activeGuestBundleID {
            nextGuest = activeGuestBundleID
        } else {
            nextGuest = self.activeGuestBundleID
        }
        return LivePlaybackState(
            trackTitle: trackTitle,
            artist: artist,
            albumArtPath: albumArtPath,
            isPlaying: isPlaying ?? self.isPlaying,
            elapsedSeconds: elapsedSeconds ?? self.elapsedSeconds,
            durationSeconds: durationSeconds,
            updatedAt: updatedAt,
            activeGuestBundleID: nextGuest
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