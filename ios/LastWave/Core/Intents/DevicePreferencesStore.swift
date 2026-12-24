import Foundation
import Observation

public enum AspectRatioBucket: String, Codable, Sendable, CaseIterable, Equatable {
    case compact
    case standard
    case tall
    case ultraTall
    case tablet
}

public struct DeviceLayoutProfile: Codable, Sendable, Equatable {
    public var deviceModelIdentifier: String
    public var screenWidthPoints: Double
    public var screenHeightPoints: Double
    public var aspectRatio: Double
    public var bucket: AspectRatioBucket
    public var playerCornerRadius: Double
    public var preferredGridColumns: Int
    public var hasCompletedOnboarding: Bool

    public init(
        deviceModelIdentifier: String,
        screenWidthPoints: Double,
        screenHeightPoints: Double,
        aspectRatio: Double,
        bucket: AspectRatioBucket,
        playerCornerRadius: Double,
        preferredGridColumns: Int,
        hasCompletedOnboarding: Bool = false
    ) {
        self.deviceModelIdentifier = deviceModelIdentifier
        self.screenWidthPoints = screenWidthPoints
        self.screenHeightPoints = screenHeightPoints
        self.aspectRatio = aspectRatio
        self.bucket = bucket
        self.playerCornerRadius = playerCornerRadius
        self.preferredGridColumns = preferredGridColumns
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    public static func detect(widthPoints: Double, heightPoints: Double, isPad: Bool = false) -> DeviceLayoutProfile {
        let model = currentModelIdentifier()
        let shortSide = max(min(widthPoints, heightPoints), 1)
        let longSide = max(widthPoints, heightPoints)
        let ratio = longSide / shortSide

        let bucket: AspectRatioBucket
        let cornerRadius: Double
        let columns: Int

        if isPad || model.hasPrefix("iPad") || shortSide >= 700 {
            bucket = .tablet
            cornerRadius = 24
            columns = 4
        } else if ratio < 1.85 {
            bucket = .compact
            cornerRadius = 16
            columns = 2
        } else if ratio < 2.10 {
            bucket = .standard
            cornerRadius = 39
            columns = 2
        } else if ratio < 2.20 {
            bucket = .tall
            cornerRadius = 47
            columns = 2
        } else {
            bucket = .ultraTall
            cornerRadius = 55
            columns = 2
        }

        return DeviceLayoutProfile(
            deviceModelIdentifier: model,
            screenWidthPoints: shortSide,
            screenHeightPoints: longSide,
            aspectRatio: ratio,
            bucket: bucket,
            playerCornerRadius: cornerRadius,
            preferredGridColumns: columns,
            hasCompletedOnboarding: false
        )
    }

    public static func currentModelIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let bytes = Mirror(reflecting: systemInfo.machine).children.compactMap { child -> UInt8? in
            guard let value = child.value as? Int8, value != 0 else { return nil }
            return UInt8(bitPattern: value)
        }
        return String(bytes: bytes, encoding: .utf8) ?? "iPhone"
    }
}

@MainActor
@Observable
public final class DevicePreferencesStore {
    public static let shared = DevicePreferencesStore()

    public var profile: DeviceLayoutProfile
    private let sync: AppGroupSync

    public init(sync: AppGroupSync = .shared) {
        self.sync = sync
        if let data = sync.defaults.data(forKey: AppGroupKeys.deviceLayoutProfile),
           let decoded = try? JSONDecoder().decode(DeviceLayoutProfile.self, from: data) {
            self.profile = decoded
        } else {
            self.profile = DeviceLayoutProfile.detect(widthPoints: 393, heightPoints: 852)
        }
    }

    public func updateScreenGeometry(widthPoints: Double, heightPoints: Double, isPad: Bool = false) {
        let onboardingDone = profile.hasCompletedOnboarding
        var detected = DeviceLayoutProfile.detect(widthPoints: widthPoints, heightPoints: heightPoints, isPad: isPad)
        detected.hasCompletedOnboarding = onboardingDone
        profile = detected
        persist()
    }

    public func markOnboardingComplete() {
        profile.hasCompletedOnboarding = true
        persist()
    }

    public func applyManualOverride(bucket: AspectRatioBucket, cornerRadius: Double, gridColumns: Int) {
        profile.bucket = bucket
        profile.playerCornerRadius = cornerRadius
        profile.preferredGridColumns = max(1, min(gridColumns, 6))
        persist()
    }

    public func resetOnboarding() {
        profile.hasCompletedOnboarding = false
        persist()
    }

    /// Applies a device layout profile restored from a LastWave backup and persists it.
    public func applyRestoredProfile(_ restored: DeviceLayoutProfile) {
        profile = restored
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        sync.defaults.set(data, forKey: AppGroupKeys.deviceLayoutProfile)
    }
}
