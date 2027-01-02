import AppIntents
import CoreFoundation
import Foundation

public extension Notification.Name {
    static let lastWaveIntentCommand = Notification.Name("com.lastwave.ios.intentCommand")
}

private func lastWaveDarwinIntentCallback(
    _ center: CFNotificationCenter?,
    _ observer: UnsafeMutableRawPointer?,
    _ name: CFNotificationName?,
    _ object: UnsafeRawPointer?,
    _ userInfo: CFDictionary?
) {
    Task { @MainActor in
        await PlaybackIntentBridge.shared.flushPendingCommandIfNeeded()
    }
}

@MainActor
public final class PlaybackIntentBridge {
    public static let shared = PlaybackIntentBridge()

    private var handler: (@MainActor @Sendable (PendingIntentCommand) async -> Void)?
    private var isDarwinRegistered = false

    private init() {}

    public func registerHandler(_ handler: @escaping @MainActor @Sendable (PendingIntentCommand) async -> Void) {
        self.handler = handler
        registerDarwinObserverIfNeeded()
    }

    public func dispatch(_ command: PendingIntentCommand) async {
        AppGroupSync.shared.enqueueIntentCommand(command)
        NotificationCenter.default.post(
            name: .lastWaveIntentCommand,
            object: nil,
            userInfo: ["command": command.rawValue]
        )
        if let handler {
            _ = AppGroupSync.shared.consumePendingIntentCommands()
            await handler(command)
        } else {
            AppGroupSync.shared.applyOptimisticIntentToSnapshot(command)
            if command == .playPause {
                let currentLive = LivePlaybackStateStore.shared.load()
                let now = Date()
                LivePlaybackStateStore.shared.save(currentLive.withUpdated(isPlaying: !currentLive.isPlaying, elapsedSeconds: currentLive.projectedElapsed(at: now), updatedAt: now))
            }
            postDarwinNotification()
        }
    }

    public func flushPendingCommandIfNeeded() async {
        guard let handler else { return }
        let commands = AppGroupSync.shared.consumePendingIntentCommands()
        for command in commands {
            await handler(command)
        }
    }

    private func registerDarwinObserverIfNeeded() {
        guard !isDarwinRegistered else { return }
        isDarwinRegistered = true
        let name = CFNotificationName(AppGroupKeys.darwinIntentNotification as CFString)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            nil,
            lastWaveDarwinIntentCallback,
            name.rawValue,
            nil,
            .deliverImmediately
        )
    }

    private func postDarwinNotification() {
        let name = CFNotificationName(AppGroupKeys.darwinIntentNotification as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            name,
            nil,
            nil,
            true
        )
    }
}

public struct PlayPauseIntent: LiveActivityIntent, AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Play or Pause"
    public static let description = IntentDescription("Toggles playback in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.playPause)
        return .result()
    }
}

public struct NextTrackIntent: LiveActivityIntent, AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Next Track"
    public static let description = IntentDescription("Skips to the next track in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.nextTrack)
        return .result()
    }
}

public struct PreviousTrackIntent: LiveActivityIntent, AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Previous Track"
    public static let description = IntentDescription("Returns to the previous track in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.previousTrack)
        return .result()
    }
}

public struct ToggleFavoriteIntent: AppIntent {
    public static let title: LocalizedStringResource = "Toggle Favorite"
    public static let description = IntentDescription("Likes or unlikes the currently playing track in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.toggleFavorite)
        return .result()
    }
}

public struct ToggleMusicHapticsIntent: AppIntent {
    public static let title: LocalizedStringResource = "Toggle Music Haptics"
    public static let description = IntentDescription("Turns real-time Music Haptics on or off in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.toggleMusicHaptics)
        return .result()
    }
}

public struct LastWaveShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayPauseIntent(),
            phrases: ["Play or pause \(.applicationName)", "Toggle playback in \(.applicationName)"],
            shortTitle: "Play / Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: NextTrackIntent(),
            phrases: ["Next song in \(.applicationName)", "Skip track in \(.applicationName)"],
            shortTitle: "Next Track",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: ToggleMusicHapticsIntent(),
            phrases: ["Toggle music haptics in \(.applicationName)"],
            shortTitle: "Music Haptics",
            systemImageName: "waveform.path.ecg"
        )
    }
}

public struct SwitchGuestIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Switch Active Guest App"
    public static let description = IntentDescription("Switches the active guest bundle tracked by the widget and Live Activity without foregrounding the app.")
    public static let openAppWhenRun: Bool = false

    @Parameter(title: "Guest Bundle ID")
    public var bundleID: String

    public init() {
        self.bundleID = ""
    }

    public init(bundleID: String) {
        self.bundleID = bundleID
    }

    public func perform() async throws -> some IntentResult {
        LivePlaybackStateStore.shared.enqueueGuestSwitch(bundleID: bundleID)
        await PlaybackIntentBridge.shared.dispatch(.switchGuest)
        return .result()
    }
}