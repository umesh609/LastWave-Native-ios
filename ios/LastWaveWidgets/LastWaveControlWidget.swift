#if canImport(WidgetKit)
import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 18.0, *)
struct LastWavePlayPauseControl: ControlWidget {
    static let kind: String = "com.lastwave.ios.control.playPause"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: PlayPauseIntent()) {
                Label("Play / Pause", systemImage: "playpause.fill")
            }
        }
        .displayName("Play / Pause")
        .description("Toggle playback in LastWave.")
    }
}

@available(iOS 18.0, *)
struct LastWaveNextTrackControl: ControlWidget {
    static let kind: String = "com.lastwave.ios.control.nextTrack"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: NextTrackIntent()) {
                Label("Next Track", systemImage: "forward.fill")
            }
        }
        .displayName("Next Track")
        .description("Skip to the next song in LastWave.")
    }
}

@available(iOS 18.0, *)
struct LastWaveHapticsControl: ControlWidget {
    static let kind: String = "com.lastwave.ios.control.musicHaptics"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: ToggleMusicHapticsIntent()) {
                Label("Music Haptics", systemImage: "waveform.path.ecg")
            }
        }
        .displayName("Music Haptics")
        .description("Turn beat-synced Music Haptics on or off.")
    }
}
#endif