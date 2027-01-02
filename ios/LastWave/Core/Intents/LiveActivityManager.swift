import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
public final class LiveActivityManager {
    public static let shared = LiveActivityManager()

    public private(set) var isPreviewActive: Bool = false
    private var lastPushedState: LivePlaybackState?
    private var lastPushDate: Date = .distantPast

    private init() {}

    public var areActivitiesEnabled: Bool {
        #if canImport(ActivityKit)
        return ActivityAuthorizationInfo().areActivitiesEnabled
        #else
        return false
        #endif
    }

    public var isActivityActive: Bool {
        #if canImport(ActivityKit)
        return !Activity<MusicLiveActivityAttributes>.activities.isEmpty
        #else
        return false
        #endif
    }

    public func start(state: LivePlaybackState, sourceAppName: String = "LastWave", isPreview: Bool = false) {
        guard areActivitiesEnabled else { return }
        #if canImport(ActivityKit)
        let now = Date()
        let contentState = MusicLiveActivityAttributes.ContentState(state: state, isPreview: isPreview)
        let content = ActivityContent(state: contentState, staleDate: now.addingTimeInterval(state.isPlaying ? 900 : 1800))

        if let existing = Activity<MusicLiveActivityAttributes>.activities.first {
            let existingID = existing.id
            Task {
                await Self.updateActivity(id: existingID, content: content)
            }
        } else {
            do {
                _ = try Activity.request(
                    attributes: MusicLiveActivityAttributes(sourceAppName: sourceAppName, sessionID: isPreview ? "preview" : "main"),
                    content: content,
                    pushType: nil
                )
            } catch {}
        }
        lastPushedState = state
        lastPushDate = now
        isPreviewActive = isPreview
        #endif
    }

    public func update(state: LivePlaybackState, force: Bool = false) {
        #if canImport(ActivityKit)
        guard !isPreviewActive || force else { return }
        guard let existing = Activity<MusicLiveActivityAttributes>.activities.first else { return }
        let now = Date()
        let changed = lastPushedState?.trackTitle != state.trackTitle
            || lastPushedState?.artist != state.artist
            || lastPushedState?.isPlaying != state.isPlaying
            || lastPushedState?.activeGuestBundleID != state.activeGuestBundleID
            || lastPushedState?.albumArtPath != state.albumArtPath
        if !force && !changed && now.timeIntervalSince(lastPushDate) < 1.5 {
            return
        }
        let contentState = MusicLiveActivityAttributes.ContentState(state: state, isPreview: isPreviewActive)
        let content = ActivityContent(state: contentState, staleDate: now.addingTimeInterval(state.isPlaying ? 900 : 1800))
        let existingID = existing.id
        lastPushedState = state
        lastPushDate = now
        Task {
            await Self.updateActivity(id: existingID, content: content)
        }
        #endif
    }

    public func end(immediate: Bool = true) {
        lastPushedState = nil
        isPreviewActive = false
        #if canImport(ActivityKit)
        let ids = Activity<MusicLiveActivityAttributes>.activities.map(\.id)
        guard !ids.isEmpty else { return }
        Task {
            await Self.endActivities(ids: ids, immediate: immediate)
        }
        #endif
    }

    public func togglePreview(isActive: Bool) {
        if isActive {
            start(state: .previewSample, sourceAppName: "Preview", isPreview: true)
        } else if isPreviewActive {
            end(immediate: true)
        }
    }

    #if canImport(ActivityKit)
    private nonisolated static func updateActivity(
        id: String,
        content: ActivityContent<MusicLiveActivityAttributes.ContentState>
    ) async {
        guard let target = Activity<MusicLiveActivityAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        await target.update(content)
    }

    private nonisolated static func endActivities(ids: [String], immediate: Bool) async {
        let idSet = Set(ids)
        let policy: ActivityUIDismissalPolicy = immediate ? .immediate : .default
        for activity in Activity<MusicLiveActivityAttributes>.activities where idSet.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: policy)
        }
    }
    #endif
}