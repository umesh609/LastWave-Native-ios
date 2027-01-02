import Foundation
import Network
import Observation

@MainActor
@Observable
public final class SmartCacheManager {
    public static let shared = SmartCacheManager()

    public static let supportedLimitsMB: [Int] = [250, 500, 1024, 2048, 4096]
    private static let limitMBKey = "cache.limit_mb.v1"
    private static let wifiOnlyKey = "cache.wifi_only_precache.v1"
    private static let prefetchCountKey = "cache.prefetch_ahead_count.v1"

    public var cacheLimitMB: Int {
        didSet {
            let clamped = max(250, min(8192, cacheLimitMB))
            if clamped != cacheLimitMB {
                cacheLimitMB = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.limitMBKey)
        }
    }

    public var wifiOnlyPreCache: Bool {
        didSet {
            UserDefaults.standard.set(wifiOnlyPreCache, forKey: Self.wifiOnlyKey)
        }
    }

    public var prefetchAheadCount: Int {
        didSet {
            let clamped = max(0, min(3, prefetchAheadCount))
            if clamped != prefetchAheadCount {
                prefetchAheadCount = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.prefetchCountKey)
        }
    }

    public private(set) var currentCacheBytes: Int64 = 0
    public private(set) var isOnWiFi: Bool = false

    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.lastwave.ios.cache.network")

    public init() {
        let savedLimit = UserDefaults.standard.integer(forKey: Self.limitMBKey)
        self.cacheLimitMB = savedLimit >= 250 ? savedLimit : 1024
        if UserDefaults.standard.object(forKey: Self.wifiOnlyKey) != nil {
            self.wifiOnlyPreCache = UserDefaults.standard.bool(forKey: Self.wifiOnlyKey)
        } else {
            self.wifiOnlyPreCache = true
        }
        if UserDefaults.standard.object(forKey: Self.prefetchCountKey) != nil {
            self.prefetchAheadCount = max(0, min(3, UserDefaults.standard.integer(forKey: Self.prefetchCountKey)))
        } else {
            self.prefetchAheadCount = 2
        }
        startMonitoringNetwork()
    }

    public var cacheLimitBytes: Int64 {
        Int64(cacheLimitMB) * 1_048_576
    }

    public var canPrefetchNow: Bool {
        guard prefetchAheadCount > 0 else { return false }
        if wifiOnlyPreCache {
            return isOnWiFi
        }
        return true
    }

    public func refreshStorageUsage(cacheStore: OfflineCacheStore) async {
        currentCacheBytes = await cacheStore.downloadStorageBytes()
    }

    public func enforceCacheLimit(cacheStore: OfflineCacheStore) async {
        let remaining = (try? await cacheStore.evictOldestCachedTracks(maxBytes: cacheLimitBytes))
            ?? (await cacheStore.downloadStorageBytes())
        currentCacheBytes = remaining
    }

    public func prefetchUpcoming(
        tracks: [PlayableTrack],
        currentIndex: Int,
        preferredQuality: AudioQualityTier,
        cacheStore: OfflineCacheStore,
        downloadManager: DownloadManager = .shared
    ) async {
        guard canPrefetchNow, !tracks.isEmpty, currentIndex >= 0 else { return }
        let start = currentIndex + 1
        let end = min(tracks.count, start + prefetchAheadCount)
        guard start < end else { return }
        await enforceCacheLimit(cacheStore: cacheStore)
        for idx in start..<end {
            let track = tracks[idx]
            if (try? await cacheStore.localFileURL(for: track.id)) != nil {
                continue
            }
            downloadManager.enqueue(
                track: track,
                preferredQuality: preferredQuality,
                cacheStore: cacheStore
            )
        }
    }

    private func startMonitoringNetwork() {
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in
                self?.isOnWiFi = wifi
            }
        }
        monitor.start(queue: monitorQueue)
    }
}