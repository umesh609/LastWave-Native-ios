import Foundation
import Observation
import SwiftUI

// MARK: - Onboarding Choices

/// Device families presented in onboarding (live preview frames + layout hints).
public enum DeviceModelPreset: String, CaseIterable, Identifiable, Sendable {
    case seCompact
    case standard61
    case pro63
    case plusProMax
    case iPad

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .seCompact: return "iPhone SE / Compact"
        case .standard61: return "iPhone 6.1\""
        case .pro63: return "iPhone Pro 6.3\""
        case .plusProMax: return "Plus / Pro Max"
        case .iPad: return "iPad"
        }
    }

    public var subtitle: String {
        switch self {
        case .seCompact: return "4.7\" – 5.4\" · 16:9"
        case .standard61: return "6.1\" · 19.5:9"
        case .pro63: return "6.3\" · 19.5:9"
        case .plusProMax: return "6.7\" – 6.9\" · 19.5:9"
        case .iPad: return "11\" – 13\" · 4:3"
        }
    }

    public var symbol: String {
        switch self {
        case .seCompact: return "iphone.gen2"
        case .standard61: return "iphone.gen3"
        case .pro63: return "iphone.gen3"
        case .plusProMax: return "iphone.gen3"
        case .iPad: return "ipad"
        }
    }

    public var tableModelIdentifier: String {
        switch self {
        case .seCompact: return "iPhoneSE"
        case .standard61: return "iPhone16,1"
        case .pro63: return "iPhone17,1"
        case .plusProMax: return "iPhone17,2"
        case .iPad: return "iPad"
        }
    }

    public var nativeRatio: CGFloat {
        switch self {
        case .seCompact: return 16.0 / 9.0
        case .standard61, .pro63, .plusProMax: return 19.5 / 9.0
        case .iPad: return 4.0 / 3.0
        }
    }

    public var defaultBucket: AspectRatioBucket {
        switch self {
        case .seCompact: return .compact
        case .standard61: return .standard
        case .pro63: return .tall
        case .plusProMax: return .ultraTall
        case .iPad: return .tablet
        }
    }

    public var gridColumns: Int {
        switch self {
        case .iPad: return 4
        default: return 2
        }
    }

    /// Logical point size used for on-device geometry hints and preview frames.
    public var logicalSize: CGSize {
        switch self {
        case .seCompact: return CGSize(width: 375, height: 667)
        case .standard61: return CGSize(width: 390, height: 844)
        case .pro63: return CGSize(width: 402, height: 874)
        case .plusProMax: return CGSize(width: 440, height: 956)
        case .iPad: return CGSize(width: 820, height: 1180)
        }
    }
}

public enum AspectRatioPreset: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case ratio19_5_9
    case ratio16_9
    case ratio4_3

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .automatic: return "Auto"
        case .ratio19_5_9: return "19.5:9"
        case .ratio16_9: return "16:9"
        case .ratio4_3: return "4:3"
        }
    }

    public var ratio: CGFloat? {
        switch self {
        case .automatic: return nil
        case .ratio19_5_9: return 19.5 / 9.0
        case .ratio16_9: return 16.0 / 9.0
        case .ratio4_3: return 4.0 / 3.0
        }
    }

    public var bucket: AspectRatioBucket? {
        switch self {
        case .automatic: return nil
        case .ratio19_5_9: return .tall
        case .ratio16_9: return .compact
        case .ratio4_3: return .tablet
        }
    }
}

public enum DensityPreset: String, CaseIterable, Identifiable, Sendable {
    case compact
    case standard
    case spacious

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .compact: return "Compact"
        case .standard: return "Standard"
        case .spacious: return "Spacious"
        }
    }

    public var symbol: String {
        switch self {
        case .compact: return "arrow.down.right.and.arrow.up.left"
        case .standard: return "equal"
        case .spacious: return "arrow.up.left.and.arrow.down.right"
        }
    }

    public var scale: CGFloat {
        switch self {
        case .compact: return 0.88
        case .standard: return 1.0
        case .spacious: return 1.14
        }
    }
}

// MARK: - Layout Metrics

public struct LayoutMetrics: Sendable, Equatable {
    public let screenPadding: CGFloat
    public let sectionSpacing: CGFloat
    public let miniPlayerHeight: CGFloat
    public let miniArtworkSize: CGFloat
    public let heroArtworkSize: CGFloat
    public let cardCornerRadius: CGFloat
    public let gridColumns: Int
    public let densityScale: CGFloat
    public let controlsSize: CGFloat
    public let lyricFontSize: CGFloat
    public let maxContentWidth: CGFloat
    public let isTablet: Bool

    public init(density: DensityPreset, bucket: AspectRatioBucket) {
        let scale = density.scale
        self.densityScale = scale
        self.isTablet = bucket == .tablet
        self.screenPadding = (bucket == .tablet ? 28 : 18) * scale
        self.sectionSpacing = (bucket == .tablet ? 28 : 20) * scale
        self.miniPlayerHeight = 62 * scale
        self.miniArtworkSize = 42 * scale
        self.heroArtworkSize = (bucket == .tablet ? 300 : 252) * scale
        self.cardCornerRadius = (bucket == .tablet ? 30 : 28) * scale
        self.gridColumns = bucket == .tablet ? 4 : 2
        self.controlsSize = 48 * scale
        self.lyricFontSize = (bucket == .tablet ? 30 : 26) * scale
        self.maxContentWidth = bucket == .tablet ? 720 : 560
    }
}

// MARK: - Layout Preferences

/// Persists onboarding device/ratio/density choices and exposes live layout metrics.
@MainActor
@Observable
public final class LayoutPreferences {
    public static let shared = LayoutPreferences()

    private static let deviceKey = "onboarding.device_model.v1"
    private static let ratioKey = "onboarding.aspect_ratio.v1"
    private static let densityKey = "onboarding.density.v1"

    private let defaults: UserDefaults

    public var devicePreset: DeviceModelPreset {
        didSet { defaults.set(devicePreset.rawValue, forKey: Self.deviceKey) }
    }

    public var aspectPreset: AspectRatioPreset {
        didSet { defaults.set(aspectPreset.rawValue, forKey: Self.ratioKey) }
    }

    public var density: DensityPreset {
        didSet { defaults.set(density.rawValue, forKey: Self.densityKey) }
    }

    /// Live root container size captured from GeometryReader so auto aspect ratios match the physical screen.
    public var liveScreenSize: CGSize = .zero

    public init(defaults: UserDefaults = AppGroupSync.shared.defaults) {
        self.defaults = defaults
        self.devicePreset = DeviceModelPreset(rawValue: defaults.string(forKey: Self.deviceKey) ?? "") ?? .pro63
        self.aspectPreset = AspectRatioPreset(rawValue: defaults.string(forKey: Self.ratioKey) ?? "") ?? .automatic
        self.density = DensityPreset(rawValue: defaults.string(forKey: Self.densityKey) ?? "") ?? .standard
    }

    /// Tall ratio (`longSide / shortSide`, e.g. `19.5 / 9.0 = 2.167`).
    public var effectiveRatio: CGFloat {
        if let manual = aspectPreset.ratio { return manual }
        if liveScreenSize.width > 1, liveScreenSize.height > 1 {
            let shortSide = min(liveScreenSize.width, liveScreenSize.height)
            let longSide = max(liveScreenSize.width, liveScreenSize.height)
            let measured = longSide / shortSide
            if measured >= 1.2 && measured <= 2.4 { return measured }
        }
        return devicePreset.nativeRatio
    }

    /// SwiftUI aspect ratio (`width / height`, e.g. `9.0 / 19.5 ≈ 0.4615` for portrait frames).
    public var portraitAspectRatio: CGFloat {
        1.0 / max(effectiveRatio, 1.0)
    }

    public var effectiveBucket: AspectRatioBucket {
        if let override = aspectPreset.bucket { return override }
        if liveScreenSize.width > 1, liveScreenSize.height > 1 {
            let shortSide = min(liveScreenSize.width, liveScreenSize.height)
            let longSide = max(liveScreenSize.width, liveScreenSize.height)
            let r = longSide / shortSide
            if shortSide >= 700 || r < 1.55 { return .tablet }
            if r < 1.85 { return .compact }
            if r < 2.10 { return .standard }
            if r < 2.20 { return .tall }
            return .ultraTall
        }
        return devicePreset.defaultBucket
    }

    public func syncLiveScreen(size: CGSize, store: DevicePreferencesStore) {
        guard size.width > 100, size.height > 100 else { return }
        guard abs(liveScreenSize.width - size.width) > 1 || abs(liveScreenSize.height - size.height) > 1 else { return }
        liveScreenSize = size
        if aspectPreset == .automatic {
            let shortSide = min(Double(size.width), Double(size.height))
            let longSide = max(Double(size.width), Double(size.height))
            store.updateScreenGeometry(widthPoints: shortSide, heightPoints: longSide, isPad: shortSide >= 700)
        }
    }

    public var effectiveCornerRadius: CGFloat {
        switch effectiveBucket {
        case .compact: return 18
        case .standard: return 39
        case .tall: return 47
        case .ultraTall: return 55
        case .tablet: return 26
        }
    }

    public var effectiveGridColumns: Int {
        effectiveBucket == .tablet ? 4 : 2
    }

    public var metrics: LayoutMetrics {
        LayoutMetrics(density: density, bucket: effectiveBucket)
    }

    /// Writes the manual override into the shared device profile so every screen and widget adapts.
    public func apply(to store: DevicePreferencesStore) {
        store.applyManualOverride(
            bucket: effectiveBucket,
            cornerRadius: Double(effectiveCornerRadius),
            gridColumns: effectiveGridColumns
        )
        store.profile.deviceModelIdentifier = devicePreset.tableModelIdentifier
        let shortSide = Double(devicePreset.logicalSize.width)
        let longSide = shortSide * Double(max(effectiveRatio, 1.0))
        store.updateScreenGeometry(widthPoints: shortSide, heightPoints: longSide, isPad: effectiveBucket == .tablet)
        store.applyManualOverride(
            bucket: effectiveBucket,
            cornerRadius: Double(effectiveCornerRadius),
            gridColumns: effectiveGridColumns
        )
    }
}
