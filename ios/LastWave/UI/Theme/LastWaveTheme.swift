import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Theme Modes & Palettes

public enum ThemeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case light
    case dark
    case amoled

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .amoled: return "Pure Black"
        }
    }

    public var symbol: String {
        switch self {
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        case .amoled: return "circle.lefthalf.filled"
        }
    }

    public var colorScheme: ColorScheme {
        self == .light ? .light : .dark
    }

    public var isPureBlack: Bool { self == .amoled }
}

/// 19 curated color palettes. The first mirrors LastWave's Liquid Glass signature;
/// the rest cover the visual languages from the Android/Flutter reference designs.
public enum LastWavePalette: Int, CaseIterable, Identifiable, Codable, Sendable {
    case liquidGlass = 0
    case aurora
    case sunset
    case ocean
    case forest
    case lavender
    case roseQuartz
    case cyberpunk
    case midnightGold
    case peach
    case mint
    case ruby
    case solar
    case arctic
    case tropical
    case cherryBlossom
    case desert
    case sage
    case prism

    public var id: Int { rawValue }

    public var name: String {
        switch self {
        case .liquidGlass: return "Liquid Glass"
        case .aurora: return "Aurora"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .lavender: return "Lavender"
        case .roseQuartz: return "Rose Quartz"
        case .cyberpunk: return "Cyberpunk"
        case .midnightGold: return "Midnight Gold"
        case .peach: return "Peach"
        case .mint: return "Mint"
        case .ruby: return "Ruby"
        case .solar: return "Solar"
        case .arctic: return "Arctic"
        case .tropical: return "Tropical"
        case .cherryBlossom: return "Cherry Blossom"
        case .desert: return "Desert"
        case .sage: return "Sage"
        case .prism: return "Prism"
        }
    }

    /// Ordered `[primary, secondary, accent, highlight]` hex values.
    public var hexColors: [UInt32] {
        switch self {
        case .liquidGlass: return [0x5E8BFF, 0xA855F7, 0x22D3EE, 0xF472B6]
        case .aurora: return [0x00C6A7, 0x3B82F6, 0x8B5CF6, 0x34D399]
        case .sunset: return [0xFF7A45, 0xF43F5E, 0xFBBF24, 0xA855F7]
        case .ocean: return [0x0EA5E9, 0x2563EB, 0x06B6D4, 0x14B8A6]
        case .forest: return [0x22C55E, 0x0F766E, 0x84CC16, 0xF59E0B]
        case .lavender: return [0x8B5CF6, 0xA78BFA, 0xEC4899, 0x60A5FA]
        case .roseQuartz: return [0xF472B6, 0xFB7185, 0xC084FC, 0xFDE68A]
        case .cyberpunk: return [0xF0ABFC, 0x22D3EE, 0xFACC15, 0xE879F9]
        case .midnightGold: return [0xD4AF37, 0x1E3A8A, 0xF59E0B, 0x64748B]
        case .peach: return [0xFF9A76, 0xFFC3A0, 0xFF6B6B, 0xFFE29F]
        case .mint: return [0x2DD4BF, 0x6EE7B7, 0x38BDF8, 0xFDE047]
        case .ruby: return [0xE11D48, 0xF43F5E, 0xFB7185, 0xFCA5A5]
        case .solar: return [0xF59E0B, 0xEF4444, 0xFDE047, 0xFB923C]
        case .arctic: return [0xE0F2FE, 0x7DD3FC, 0x93C5FD, 0xA5F3FC]
        case .tropical: return [0x10B981, 0x06B6D4, 0xFACC15, 0xF472B6]
        case .cherryBlossom: return [0xFFB7C5, 0xF472B6, 0xF9A8D4, 0xC4B5FD]
        case .desert: return [0xD97706, 0xB45309, 0xFBBF24, 0x92400E]
        case .sage: return [0x8A9A5B, 0x6B8E6B, 0xA3B18A, 0xD4C5A9]
        case .prism: return [0xFF3B30, 0xFF9500, 0x34C759, 0x5856D6]
        }
    }

    public var colors: [Color] { hexColors.map { Color(hex: $0) } }

    public var accent: Color { Color(hex: hexColors[0]) }
    public var secondary: Color { Color(hex: hexColors[1]) }
    public var tertiary: Color { Color(hex: hexColors[2]) }
}

// MARK: - Color Helpers

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    init(hexString: String, fallback: UInt32 = 0x8B5CF6) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        self.init(hex: UInt32(cleaned, radix: 16) ?? fallback)
    }

    /// Resolves a `Color` into linear RGB components for Metal shader arguments.
    func resolvedRGB(in scheme: ColorScheme) -> SIMD3<Float> {
        let ui = UIColor(self).resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .light ? .light : .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return SIMD3<Float>(Float(r), Float(g), Float(b))
        }
        var w: CGFloat = 0
        if ui.getWhite(&w, alpha: &a) {
            return SIMD3<Float>(Float(w), Float(w), Float(w))
        }
        return SIMD3<Float>(0.5, 0.5, 0.5)
    }
}

public extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

// MARK: - Theme Controller

@MainActor
@Observable
public final class ThemeController {
    private static let modeKey = "lastwave.theme.mode.v1"
    private static let paletteKey = "lastwave.theme.palette.v1"
    private static let backdropKey = "lastwave.theme.backdrop.v1"
    private static let glassKey = "lastwave.theme.glassStrength.v1"

    private let defaults: UserDefaults

    public var mode: ThemeMode {
        didSet { defaults.set(mode.rawValue, forKey: Self.modeKey) }
    }

    public var palette: LastWavePalette {
        didSet { defaults.set(palette.rawValue, forKey: Self.paletteKey) }
    }

    public var animatedBackdrop: Bool {
        didSet { defaults.set(animatedBackdrop, forKey: Self.backdropKey) }
    }

    public var glassStrength: Double {
        didSet { defaults.set(glassStrength, forKey: Self.glassKey) }
    }

    public init(defaults: UserDefaults = AppGroupSync.shared.defaults) {
        self.defaults = defaults
        self.mode = ThemeMode(rawValue: defaults.string(forKey: Self.modeKey) ?? "") ?? .dark
        self.palette = LastWavePalette(rawValue: defaults.integer(forKey: Self.paletteKey)) ?? .liquidGlass
        self.animatedBackdrop = defaults.object(forKey: Self.backdropKey) as? Bool ?? true
        let storedStrength = defaults.object(forKey: Self.glassKey) as? Double ?? 1.0
        self.glassStrength = min(max(storedStrength, 0.0), 1.6)
    }

    public var colorScheme: ColorScheme { mode.colorScheme }
    public var isPureBlack: Bool { mode.isPureBlack }
    public var accent: Color { palette.accent }
    public var accentSecondary: Color { palette.secondary }

    /// Screen-level background gradient, respecting Light / Dark / Pure Black AMOLED.
    public var backgroundGradient: LinearGradient {
        switch mode {
        case .light:
            return LinearGradient(
                colors: [
                    Color.white,
                    palette.colors[0].opacity(0.16),
                    palette.colors[1].opacity(0.12),
                    Color(white: 0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .dark:
            return LinearGradient(
                colors: [
                    Color(hex: 0x080A12),
                    Color(hex: 0x111528),
                    palette.colors[0].opacity(0.22),
                    Color(hex: 0x05060B)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .amoled:
            return LinearGradient(
                colors: [.black, .black, palette.colors[0].opacity(0.10), .black],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    public var primaryText: Color {
        mode == .light ? Color(hex: 0x0B1020) : .white
    }

    public var secondaryText: Color {
        mode == .light ? Color(hex: 0x3B4256).opacity(0.72) : Color.white.opacity(0.64)
    }

    public var surfaceTint: Color {
        switch mode {
        case .light: return Color.white.opacity(0.55)
        case .dark: return Color.white.opacity(0.08)
        case .amoled: return Color.white.opacity(0.05)
        }
    }

    public var hairline: Color {
        mode == .light ? Color.black.opacity(0.08) : Color.white.opacity(0.14)
    }

    /// Nine colors for the 3x3 MeshGradient backgrounds.
    public func meshColors(alpha: Double = 1.0) -> [Color] {
        let c = palette.colors
        let base: Color = mode == .light ? Color.white : (mode == .amoled ? Color.black : Color(hex: 0x0A0D1A))
        return [
            base,
            c[0].opacity(0.85 * alpha),
            base,
            c[1].opacity(0.80 * alpha),
            c[2].opacity(0.45 * alpha),
            c[3].opacity(0.75 * alpha),
            base,
            c[0].opacity(0.70 * alpha),
            base
        ]
    }

    public func cyclePalette() {
        let all = LastWavePalette.allCases
        let next = (palette.rawValue + 1) % all.count
        palette = LastWavePalette(rawValue: next) ?? .liquidGlass
    }
}
