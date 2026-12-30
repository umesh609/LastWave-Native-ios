import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
public final class NowPlayingLiveActivityController {
    public static let shared = NowPlayingLiveActivityController()

    private var lastPushDate: Date = .distantPast
    private var lastPushedTrackId: String?
    private var lastPushedPlaying: Bool?
    private var lastPushedFavorite: Bool?
    private var lastPushedHaptics: Bool?
    private var lastPushedConfig: DynamicIslandConfig?

    private init() {}

    public func sync(
        track: PlayableTrack?,
        isPlaying: Bool,
        isFavorite: Bool,
        isHapticsEnabled: Bool,
        positionMs: Int64,
        durationMs: Int64,
        qualityBadge: String?,
        lyricLine: String?,
        hasArtwork: Bool,
        force: Bool = false
    ) {
        let store = DynamicIslandPreferencesStore.shared
        let config = store.config
        guard store.shouldRunSystemLiveActivity, let track else {
            endAllActivities()
            return
        }

        let stateChanged = lastPushedTrackId != track.id
            || lastPushedPlaying != isPlaying
            || lastPushedFavorite != isFavorite
            || lastPushedHaptics != isHapticsEnabled
            || lastPushedConfig != config

        let now = Date()
        if !force && !stateChanged && now.timeIntervalSince(lastPushDate) < 1.5 {
            return
        }

        lastPushDate = now
        lastPushedTrackId = track.id
        lastPushedPlaying = isPlaying
        lastPushedFavorite = isFavorite
        lastPushedHaptics = isHapticsEnabled
        lastPushedConfig = config

        #if canImport(ActivityKit)
        let clippedLyric: String? = {
            guard config.showLyricsSnippet, let raw = lyricLine?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return nil
            }
            return raw.count > 90 ? String(raw.prefix(87)) + "..." : raw
        }()
        let clampedPos = durationMs > 0 ? min(max(0, positionMs), durationMs) : max(0, positionMs)
        let contentState = LastWaveNowPlayingAttributes.ContentState(
            trackId: track.id,
            title: String(track.title.prefix(80)),
            artist: String(track.artist.prefix(80)),
            qualityBadge: config.showQualityBadge ? qualityBadge.map { String($0.prefix(32)) } : nil,
            isPlaying: isPlaying,
            isFavorite: isFavorite,
            isHapticsEnabled: isHapticsEnabled,
            positionMs: clampedPos,
            durationMs: max(0, durationMs),
            updatedAt: now,
            lyricLine: clippedLyric,
            hasArtwork: hasArtwork,
            style: config.style,
            showProgressBar: config.showProgressBar,
            showQualityBadge: config.showQualityBadge,
            showLyricsSnippet: config.showLyricsSnippet,
            showControls: config.showControls
        )
        let content = ActivityContent(state: contentState, staleDate: now.addingTimeInterval(isPlaying ? 900 : 1800))

        if let existing = Activity<LastWaveNowPlayingAttributes>.activities.first {
            let existingId = existing.id
            Task {
                await Self.updateActivity(id: existingId, content: content)
            }
        } else {
            do {
                _ = try Activity.request(
                    attributes: LastWaveNowPlayingAttributes(),
                    content: content,
                    pushType: nil
                )
            } catch {}
        }
        #endif
    }

    public func endAllActivities() {
        lastPushedTrackId = nil
        lastPushedPlaying = nil
        lastPushedFavorite = nil
        lastPushedHaptics = nil
        lastPushedConfig = nil
        #if canImport(ActivityKit)
        let ids = Activity<LastWaveNowPlayingAttributes>.activities.map(\.id)
        guard !ids.isEmpty else { return }
        Task {
            await Self.endActivities(ids: ids)
        }
        #endif
    }

    #if canImport(ActivityKit)
    private nonisolated static func updateActivity(
        id: String,
        content: ActivityContent<LastWaveNowPlayingAttributes.ContentState>
    ) async {
        guard let target = Activity<LastWaveNowPlayingAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        await target.update(content)
    }

    private nonisolated static func endActivities(ids: [String]) async {
        let idSet = Set(ids)
        for activity in Activity<LastWaveNowPlayingAttributes>.activities where idSet.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
    #endif
}