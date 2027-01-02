import Foundation
import Observation

@MainActor
@Observable
public final class CrossfadeCoordinator {
    public static let shared = CrossfadeCoordinator()

    private static let crossfadeSecondsKey = "audio.crossfade_seconds.v1"
    private static let gaplessEnabledKey = "audio.gapless_enabled.v1"

    public var crossfadeSeconds: Double {
        didSet {
            let clamped = min(12.0, max(0.0, crossfadeSeconds.isFinite ? crossfadeSeconds : 0.0))
            if clamped != crossfadeSeconds {
                crossfadeSeconds = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.crossfadeSecondsKey)
        }
    }

    public var gaplessEnabled: Bool {
        didSet {
            UserDefaults.standard.set(gaplessEnabled, forKey: Self.gaplessEnabledKey)
        }
    }

    public init() {
        let savedFade = UserDefaults.standard.double(forKey: Self.crossfadeSecondsKey)
        self.crossfadeSeconds = min(12.0, max(0.0, savedFade.isFinite ? savedFade : 0.0))
        if UserDefaults.standard.object(forKey: Self.gaplessEnabledKey) != nil {
            self.gaplessEnabled = UserDefaults.standard.bool(forKey: Self.gaplessEnabledKey)
        } else {
            self.gaplessEnabled = true
        }
    }

    public var isAutoCrossfadeActive: Bool {
        crossfadeSeconds >= 0.5
    }
}