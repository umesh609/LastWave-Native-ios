import AppIntents
import Foundation

public extension Notification.Name {
    static let lastWaveIntentCommand = Notification.Name("com.lastwave.ios.intentCommand")
}

@MainActor
public final class PlaybackIntentBridge {
    public static let shared = PlaybackIntentBridge()

    private var handler: (@MainActor @Sendable (PendingIntentCommand) async -> Void)?

    private init() {}

    public func registerHandler(_ handler: @escaping @MainActor @Sendable (PendingIntentCommand) async -> Void) {
        self.handler = handler
    }

    public func dispatch(_ command: PendingIntentCommand) async {
        AppGroupSync.shared.enqueueIntentCommand(command)
        NotificationCenter.default.post(
            name: .lastWaveIntentCommand,
            object: nil,
            userInfo: ["command": command.rawValue]
        )
        if let handler {
            _ = AppGroupSync.shared.consumePendingIntentCommand()
            await handler(command)
        }
    }

    public func flushPendingCommandIfNeeded() async {
        guard let handler, let pending = AppGroupSync.shared.consumePendingIntentCommand() else { return }
        await handler(pending)
    }
}

public struct PlayPauseIntent: AppIntent, AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Play or Pause"
    public static let description = IntentDescription("Toggles playback in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.playPause)
        return .result()
    }
}

public struct NextTrackIntent: AppIntent, AudioPlaybackIntent {
    public static let title: LocalizedStringResource = "Next Track"
    public static let description = IntentDescription("Skips to the next track in LastWave.")
    public static let openAppWhenRun: Bool = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await PlaybackIntentBridge.shared.dispatch(.nextTrack)
        return .result()
    }
}

public struct PreviousTrackIntent: AppIntent, AudioPlaybackIntent {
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
