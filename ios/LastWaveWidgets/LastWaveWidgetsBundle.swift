import SwiftUI
import WidgetKit

@main
struct LastWaveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LastWaveHomeWidget()
        LastWaveKaraokeWidget()
        LastWaveLockWidget()
        LiveNowPlayingWidget()
        #if canImport(ActivityKit)
        LastWaveLiveActivityWidget()
        MusicLiveActivityWidget()
        #endif
        #if canImport(WidgetKit)
        if #available(iOS 18.0, *) {
            LastWavePlayPauseControl()
            LastWaveNextTrackControl()
            LastWaveHapticsControl()
            LastWaveSleepTimerControl()
            LastWaveSpeedControl()
        }
        #endif
    }
}