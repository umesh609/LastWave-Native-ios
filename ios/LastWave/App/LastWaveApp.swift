import SwiftUI

@main
struct LastWaveApp: App {
    @State private var theme = ThemeController()
    @State private var layout = LayoutPreferences()
    @State private var devicePrefs = DevicePreferencesStore.shared
    @State private var appModel = LastWaveAppModel.makeDefault()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(theme)
                .environment(layout)
                .environment(devicePrefs)
                .environment(appModel)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.accent)
        }
    }
}
