import SwiftUI
import WidgetKit

@main
struct LastWaveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LastWaveHomeWidget()
        LastWaveKaraokeWidget()
        LastWaveLockWidget()
        #if canImport(ActivityKit)
        LastWaveLiveActivityWidget()
        #endif
        #if canImport(WidgetKit)
        if #available(iOS 18.0, *) {
            LastWavePlayPauseControl()
            LastWaveNextTrackControl()
            LastWaveHapticsControl()
        }
        #endif
    }
}