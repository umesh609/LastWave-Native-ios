import SwiftUI
import WidgetKit

@main
struct LastWaveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LastWaveHomeWidget()
        LastWaveLockWidget()
        #if canImport(ActivityKit)
        LastWaveLiveActivityWidget()
        #endif
    }
}