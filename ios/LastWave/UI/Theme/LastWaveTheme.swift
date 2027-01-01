import Foundation
import Observation
import SwiftUI
import UIKit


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

public enum LastWavePalette: Int, CaseIterable, Identifiable, Codable, Sendable {
    case cobalt = 0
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
        case .cobalt: return "LastWave Signature"
        case .aurora: return "Crimson"
        case .sunset: return "Violet"
        case .ocean: return "Ocean"
        case .forest: return "Sage"
        case .lavender: return "Amber"
        case .roseQuartz: return "Rose"
        case .cyberpunk: return "Vanilla Gold"
        case .midnightGold: return "Monochrome"
        case .peach: return "Oceanic Midnight"
        case .mint: return "Emerald Silk"
        case .ruby: return "After Hours Crimson"
        case .solar: return "Ultramarine Cascade"
        case .arctic: return "Cover Story"
        case .tropical: return "Oceanic Jade"
        case .cherryBlossom: return "Temporal Orbit"
        case .desert: return "Night Rider Galaxy"
        case .sage: return "Glass Archive"
        case .prism: return "Theatrical Poster"
        }
    }

    public var hexColors: [UInt32] {
        switch self {
        case .cobalt: return [0xC9FB00, 0x38E5B7, 0x22D3EE, 0xF472B6]
        case .aurora: return [0xE03030, 0xFF8A80, 0xFFB74D, 0xF472B6]
        case .sunset: return [0x7C4DFF, 0xB388FF, 0x22D3EE, 0xF472B6]
        case .ocean: return [0x2196C6, 0x67E8F9, 0x3B82F6, 0x34D399]
        case .forest: return [0x6B9E6B, 0xA5D6A7, 0x84CC16, 0xFBBF24]
        case .lavender: return [0xE0A030, 0xFFD54F, 0xFF8A45, 0xF43F5E]
        case .roseQuartz: return [0xE0507A, 0xF48FB1, 0xFB7185, 0xC084FC]
        case .cyberpunk: return [0xD9BD82, 0xFDE68A, 0xF59E0B, 0xFCD34D]
        case .midnightGold: return [0x777777, 0xCBD5E1, 0x9CA3AF, 0xE4E4E7]
        case .peach: return [0x67E8F9, 0x467D91, 0x818CF8, 0x22D3EE]
        case .mint: return [0xB5DF8E, 0x147E70, 0x34D399, 0xFDE047]
        case .ruby: return [0xF29B58, 0x8C252B, 0xF43F5E, 0xFBBF24]
        case .solar: return [0x818CF8, 0x1D4ED8, 0x60A5FA, 0xA78BFA]
        case .arctic: return [0xFDE68A, 0x3F1D24, 0xF59E0B, 0xF472B6]
        case .tropical: return [0xA8DFCD, 0x467B79, 0x67E8F9, 0x34D399]
        case .cherryBlossom: return [0xFEF3C7, 0xD97706, 0xF59E0B, 0xFDE68A]
        case .desert: return [0xCBD5E1, 0x475569, 0x94A3B8, 0xE2E8F0]
        case .sage: return [0xFDE68A, 0xF97316, 0xFB923C, 0xFACC15]
        case .prism: return [0xD8B47A, 0x702B32, 0xB45309, 0xFCA5A5]
        }
    }

    public var surfaceHex: UInt32 {
        switch self {
        case .cobalt: return 0x012226
        case .aurora: return 0x1A0A0B
        case .sunset: return 0x110D1F
        case .ocean: return 0x091820
        case .forest: return 0x0D170E
        case .lavender: return 0x1A1308
        case .roseQuartz: return 0x1C0B12
        case .cyberpunk: return 0x17140D
        case .midnightGold: return 0x111113
        case .peach: return 0x080F1C
        case .mint: return 0x052E35
        case .ruby: return 0x090E19
        case .solar: return 0x0B1033
        case .arctic: return 0x18181B
        case .tropical: return 0x041826
        case .cherryBlossom: return 0x090C18
        case .desert: return 0x090C18
        case .sage: return 0x0A0E18
        case .prism: return 0x090D14
        }
    }

    public var colors: [Color] { hexColors.map { Color(hex: $0) } }

    public var accent: Color { Color(hex: hexColors[0]) }
    public var secondary: Color { Color(hex: hexColors[1]) }
    public var tertiary: Color { Color(hex: hexColors[2]) }
    public var surface: Color { Color(hex: surfaceHex) }
    public var accentHex: String { String(format: "#%06X", hexColors[0]) }
}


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

    var relativeLuminance: Double {
        let rgb = resolvedRGB(in: .light)
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(Double(rgb.x)) + 0.7152 * lin(Double(rgb.y)) + 0.0722 * lin(Double(rgb.z))
    }

    func contrastRatio(against other: Color) -> Double {
        let l1 = relativeLuminance, l2 = other.relativeLuminance
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    var contrastingForeground: Color {
        contrastRatio(against: .white) >= contrastRatio(against: .black) ? .white : .black
    }

    func mixed(with other: Color, fraction: Double) -> Color {
        let t = min(1.0, max(0.0, fraction))
        let u1 = UIColor(self)
        let u2 = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 1
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 1
        if !u1.getRed(&r1, green: &g1, blue: &b1, alpha: &a1) {
            var w: CGFloat = 0; u1.getWhite(&w, alpha: &a1); r1 = w; g1 = w; b1 = w
        }
        if !u2.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) {
            var w: CGFloat = 0; u2.getWhite(&w, alpha: &a2); r2 = w; g2 = w; b2 = w
        }
        return Color(
            .sRGB,
            red: Double(r1) + (Double(r2) - Double(r1)) * t,
            green: Double(g1) + (Double(g2) - Double(g1)) * t,
            blue: Double(b1) + (Double(b2) - Double(b1)) * t,
            opacity: Double(a1) + (Double(a2) - Double(a1)) * t
        )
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


public enum UIExperienceStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case appleMusic = "apple_music"
    case kavsoft = "kavsoft"
    case waves = "waves"
    case eeveeSpotify = "eevee_spotify"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .kavsoft: return "Liquid Glass"
        case .waves: return "Waves"
        case .eeveeSpotify: return "Spotify"
        }
    }

    public var subtitle: String {
        switch self {
        case .appleMusic: return "iOS 26 Liquid Glass & vibrant stage"
        case .kavsoft: return "Morphing dock, Search orb & carousel glass"
        case .waves: return "Connected tonal cards from LastWave"
        case .eeveeSpotify: return "Album-tinted Liquid Glass & dark frosted stage"
        }
    }

    public var symbol: String {
        switch self {
        case .appleMusic: return "music.note.house.fill"
        case .kavsoft: return "square.stack.3d.up.fill"
        case .waves: return "waveform"
        case .eeveeSpotify: return "drop.fill"
        }
    }

    public static func fromStored(_ raw: String?) -> UIExperienceStyle {
        switch raw {
        case "apple_music", "liquid_glass": return .appleMusic
        case "kavsoft": return .kavsoft
        case "waves", "clash_wave": return .waves
        case "eevee_spotify": return .eeveeSpotify
        default: return .appleMusic
        }
    }
}


@MainActor
@Observable
public final class ThemeController {
    private static let modeKey = "lastwave.theme.mode.v1"
    private static let paletteKey = "lastwave.theme.palette.v1"
    private static let backdropKey = "lastwave.theme.backdrop.v1"
    private static let uiStyleKey = "lastwave.theme.ui_style.v1"
    private static let autoAlbumColorKey = "lastwave.theme.auto_album_color.v1"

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

    public var uiStyle: UIExperienceStyle {
        didSet {
            defaults.set(uiStyle.rawValue, forKey: Self.uiStyleKey)
            if oldValue != uiStyle {
                AppGroupSync.shared.refreshUIStyleInSnapshot(uiStyle.rawValue)
            }
        }
    }

    public var autoAlbumArtColor: Bool {
        didSet { defaults.set(autoAlbumArtColor, forKey: Self.autoAlbumColorKey) }
    }

    public var dynamicArtworkAccent: Color?
    public var dynamicArtworkSecondary: Color?

    public init(defaults: UserDefaults = AppGroupSync.shared.defaults) {
        self.defaults = defaults
        self.mode = ThemeMode(rawValue: defaults.string(forKey: Self.modeKey) ?? "") ?? .dark
        self.palette = LastWavePalette(rawValue: defaults.integer(forKey: Self.paletteKey)) ?? .cobalt
        self.animatedBackdrop = defaults.object(forKey: Self.backdropKey) as? Bool ?? true
        let initialStyle = UIExperienceStyle.fromStored(defaults.string(forKey: Self.uiStyleKey))
        self.uiStyle = initialStyle
        self.autoAlbumArtColor = defaults.object(forKey: Self.autoAlbumColorKey) as? Bool ?? false
        if defaults.string(forKey: Self.uiStyleKey) == nil {
            defaults.set(initialStyle.rawValue, forKey: Self.uiStyleKey)
        }
    }

    public var colorScheme: ColorScheme { mode.colorScheme }
    public var isPureBlack: Bool { mode.isPureBlack }
    public var isDark: Bool { mode != .light }

    public var accent: Color {
        if autoAlbumArtColor, let dynamicArtworkAccent { return dynamicArtworkAccent }
        return palette.accent
    }

    public var accentSecondary: Color {
        if autoAlbumArtColor, let dynamicArtworkSecondary { return dynamicArtworkSecondary }
        return palette.secondary
    }

    public var accentHex: String {
        if autoAlbumArtColor, dynamicArtworkAccent != nil {
            let rgb = accent.resolvedRGB(in: colorScheme)
            let r = Int(min(255, max(0, (rgb.x * 255).rounded())))
            let g = Int(min(255, max(0, (rgb.y * 255).rounded())))
            let b = Int(min(255, max(0, (rgb.z * 255).rounded())))
            return String(format: "#%02X%02X%02X", r, g, b)
        }
        return palette.accentHex
    }

    public func updateArtworkAccent(from meshColors: [Color], hasTrack: Bool) {
        guard hasTrack, meshColors.count >= 6 else {
            dynamicArtworkAccent = nil
            dynamicArtworkSecondary = nil
            return
        }
        let primary = tunedArtworkColor(meshColors[4], fallback: palette.accent)
        let secondary = tunedArtworkColor(meshColors[5], fallback: palette.secondary)
        dynamicArtworkAccent = primary
        dynamicArtworkSecondary = secondary
    }

    private func tunedArtworkColor(_ raw: Color, fallback: Color) -> Color {
        let ui = UIColor(raw)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return fallback
        }
        if s < 0.08 && b < 0.20 {
            return fallback
        }
        let tunedS = s > 0.08 ? min(max(s, 0.42), 0.92) : 0.14
        let tunedB = min(max(b, 0.56), 0.92)
        return Color(uiColor: UIColor(hue: h, saturation: tunedS, brightness: tunedB, alpha: 1.0))
    }


    public var background: Color {
        switch mode {
        case .light: return Color(hex: 0xF2F2F7)
        case .dark: return Color(hex: 0x161618)
        case .amoled: return Color.black
        }
    }

    public var surface: Color {
        switch mode {
        case .light: return Color.white
        case .dark: return Color(hex: 0x1C1C1E)
        case .amoled: return Color(hex: 0x141416)
        }
    }

    public var surfaceElevated: Color {
        switch mode {
        case .light: return Color(hex: 0xE9E9EE)
        case .dark: return Color(hex: 0x2C2C2E)
        case .amoled: return Color(hex: 0x1F1F22)
        }
    }

    public var backgroundGradient: LinearGradient {
        switch mode {
        case .light:
            return LinearGradient(
                colors: [Color(hex: 0xEDEDF2), Color(hex: 0xF7F7FA), Color.white],
                startPoint: .top,
                endPoint: .bottom
            )
        case .dark:
            return LinearGradient(
                colors: [Color(hex: 0x222226), Color(hex: 0x151518), Color(hex: 0x101014)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .amoled:
            return LinearGradient(
                colors: [Color(hex: 0x0C0C0E), Color(hex: 0x050506), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    public var primaryText: Color {
        mode == .light ? Color(hex: 0x000000) : .white
    }

    public var secondaryText: Color {
        mode == .light ? Color(hex: 0x3C3C43, opacity: 0.68) : Color.white.opacity(0.62)
    }

    public var surfaceTint: Color {
        switch mode {
        case .light: return Color.black.opacity(0.06)
        case .dark: return Color.white.opacity(0.10)
        case .amoled: return Color.white.opacity(0.08)
        }
    }

    public var hairline: Color {
        mode == .light ? Color.black.opacity(0.12) : Color.white.opacity(0.14)
    }

    public var hairlineBorder: Color {
        mode == .light ? Color.black.opacity(0.08) : Color.white.opacity(0.10)
    }

    public var subtleFill: Color {
        mode == .light ? Color.black.opacity(0.055) : Color.white.opacity(0.085)
    }

    public var accentForeground: Color { accent.contrastingForeground }

    public var accentOnSurface: Color { readableAccent(against: surface) }

    public var accentOnBackground: Color { readableAccent(against: background) }

    public func readableAccent(against bg: Color, minimumRatio: Double = 4.5) -> Color {
        if accent.contrastRatio(against: bg) >= minimumRatio { return accent }
        let ui = UIColor(accent)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return bg.relativeLuminance > 0.5 ? Color(hex: 0x18181B) : Color(hex: 0xF4F4F5)
        }
        let lightBg = bg.relativeLuminance > 0.5
        if lightBg {
            var candB = b
            var candS = min(1.0, max(s, s > 0.08 ? 0.58 : 0.0))
            for _ in 0..<14 {
                candB = max(0.14, candB - 0.065)
                let candidate = Color(uiColor: UIColor(hue: h, saturation: candS, brightness: candB, alpha: 1.0))
                if candidate.contrastRatio(against: bg) >= minimumRatio { return candidate }
                candS = min(1.0, candS + 0.03)
            }
            return Color(uiColor: UIColor(hue: h, saturation: candS, brightness: 0.24, alpha: 1.0))
        } else {
            var candB = b
            var candS = s
            for _ in 0..<14 {
                candB = min(1.0, candB + 0.07)
                if candB >= 0.94 { candS = max(0.18, candS - 0.07) }
                let candidate = Color(uiColor: UIColor(hue: h, saturation: candS, brightness: candB, alpha: 1.0))
                if candidate.contrastRatio(against: bg) >= minimumRatio { return candidate }
            }
            return Color(uiColor: UIColor(hue: h, saturation: 0.24, brightness: 0.96, alpha: 1.0))
        }
    }

    public var glassSelectedForeground: Color {
        glassAdjustedForeground(for: accent)
    }

    public var glassSelectedLensTint: Color {
        glassAdjustedLensTint(for: accent)
    }

    public var glassUnselectedForeground: Color {
        mode == .light ? Color.black.opacity(0.45) : Color.white.opacity(0.54)
    }

    public func glassAdjustedForeground(for baseColor: Color, reduceTransparency: Bool = false) -> Color {
        if reduceTransparency {
            return baseColor.contrastingForeground
        }
        let ui = UIColor(baseColor)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return mode == .light ? Color(hex: 0x111114) : Color(hex: 0xFFFFFF)
        }
        if mode == .light {
            let richS = s > 0.06 ? min(1.0, max(s, 0.80)) : 0.0
            let deepB = min(b, 0.44)
            return Color(uiColor: UIColor(hue: h, saturation: richS, brightness: deepB, alpha: 1.0))
        } else {
            let crispS = s > 0.06 ? min(max(s * 0.82, 0.28), 0.72) : 0.0
            let brightB = max(b, 0.96)
            return Color(uiColor: UIColor(hue: h, saturation: crispS, brightness: brightB, alpha: 1.0))
        }
    }

    public func glassAdjustedLensTint(for baseColor: Color) -> Color {
        let ui = UIColor(baseColor)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return baseColor
        }
        if mode == .light {
            let richS = s > 0.06 ? min(1.0, max(s, 0.78)) : 0.0
            let deepB = min(b, 0.56)
            return Color(uiColor: UIColor(hue: h, saturation: richS, brightness: deepB, alpha: 1.0))
        } else {
            let crispS = s > 0.06 ? min(max(s, 0.36), 0.82) : 0.0
            let brightB = max(b, 0.90)
            return Color(uiColor: UIColor(hue: h, saturation: crispS, brightness: brightB, alpha: 1.0))
        }
    }

    public func meshColors(alpha: Double = 1.0) -> [Color] {
        let c = palette.colors
        let p0 = accent
        let p1 = accentSecondary
        let base: Color = mode == .light ? Color(hex: 0xF2F2F7) : (mode == .amoled ? .black : Color(hex: 0x111113))
        return [
            base,
            p0.opacity(0.82 * alpha),
            base,
            p1.opacity(0.78 * alpha),
            c[2].opacity(0.48 * alpha),
            c[3].opacity(0.70 * alpha),
            base,
            p0.opacity(0.66 * alpha),
            base
        ]
    }

    public func cyclePalette() {
        let all = LastWavePalette.allCases
        let next = (palette.rawValue + 1) % all.count
        palette = LastWavePalette(rawValue: next) ?? .cobalt
    }
}
