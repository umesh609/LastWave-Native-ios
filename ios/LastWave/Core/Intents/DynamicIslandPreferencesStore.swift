import Foundation
import Observation
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
@Observable
public final class DynamicIslandPreferencesStore {
    public static let shared = DynamicIslandPreferencesStore()

    public var config: DynamicIslandConfig {
        didSet {
            guard config != oldValue else { return }
            persist()
            onConfigChanged?()
        }
    }

    public var preferCustomDynamicIsland: Bool {
        didSet {
            guard preferCustomDynamicIsland != oldValue else { return }
            UserDefaults.standard.set(preferCustomDynamicIsland, forKey: AppGroupKeys.preferCustomDynamicIsland)
            AppGroupSync.shared.defaults.set(preferCustomDynamicIsland, forKey: AppGroupKeys.preferCustomDynamicIsland)
            onPreferCustomDynamicIslandChanged?(preferCustomDynamicIsland)
            onConfigChanged?()
        }
    }

    @ObservationIgnored public var onConfigChanged: (@MainActor () -> Void)?
    @ObservationIgnored public var onPreferCustomDynamicIslandChanged: (@MainActor (Bool) -> Void)?

    public init() {
        if let data = AppGroupSync.shared.defaults.data(forKey: AppGroupKeys.dynamicIslandConfig),
           let decoded = try? JSONDecoder().decode(DynamicIslandConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = .default
        }
        self.preferCustomDynamicIsland = UserDefaults.standard.bool(forKey: AppGroupKeys.preferCustomDynamicIsland)
    }

    public var isRunningInLiveContainer: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["LC_HOME_PATH"] != nil { return true }
        if let bundleID = Bundle.main.bundleIdentifier?.lowercased(), bundleID.contains("livecontainer") {
            return true
        }
        if Bundle.main.bundlePath.range(of: "livecontainer", options: .caseInsensitive) != nil {
            return true
        }
        if NSHomeDirectory().range(of: "livecontainer", options: .caseInsensitive) != nil {
            return true
        }
        return false
    }

    public var isAppGroupAvailable: Bool {
        AppGroupSync.shared.isUsingSharedContainer
    }

    public var isSystemLiveActivityAvailable: Bool {
        #if canImport(ActivityKit)
        return ActivityAuthorizationInfo().areActivitiesEnabled
        #else
        return false
        #endif
    }

    public var shouldShowInAppOverlay: Bool {
        false
    }

    public var shouldRunSystemLiveActivity: Bool {
        config.isEnabled && !preferCustomDynamicIsland && isSystemLiveActivityAvailable
    }

    public func setEnabled(_ enabled: Bool) {
        config.isEnabled = enabled
    }

    public func setPreferCustomDynamicIsland(_ enabled: Bool) {
        preferCustomDynamicIsland = enabled
    }

    public func syncPreferCustomFromDefaults() {
        let stored = UserDefaults.standard.bool(forKey: AppGroupKeys.preferCustomDynamicIsland)
        if stored != preferCustomDynamicIsland {
            preferCustomDynamicIsland = stored
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        AppGroupSync.shared.defaults.set(data, forKey: AppGroupKeys.dynamicIslandConfig)
    }
}