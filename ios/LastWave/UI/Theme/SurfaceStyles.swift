import SwiftUI

// MARK: - Motion & Geometry Tokens

/// Shared spring curves matching the iOS 26 expressive motion feel of the reference shell.
public enum ExpressiveMotion {
    public static let spring = Animation.spring(response: 0.36, dampingFraction: 0.78)
    public static let gentle = Animation.spring(response: 0.55, dampingFraction: 0.86)
    public static let snappy = Animation.spring(response: 0.26, dampingFraction: 0.72)
}

/// Unified geometric corner radius tokens across LastWave iOS surfaces.
public enum LastWaveRadius {
    public static let dock: CGFloat = 32
    public static let miniPlayer: CGFloat = 26
    public static let hero: CGFloat = 24
    public static let card: CGFloat = 20
    public static let row: CGFloat = 14
    public static let chip: CGFloat = 12
    public static let artworkHero: CGFloat = 28
    public static let artworkMedium: CGFloat = 16
    public static let artworkThumb: CGFloat = 10
}

private struct LastWaveBottomClearanceKey: EnvironmentKey {
    static let defaultValue: CGFloat = 160
}

public extension EnvironmentValues {
    /// Clearance injected by `RootTabView` so scroll content can clear the floating dock + playback bar.
    var lastWaveBottomClearance: CGFloat {
        get { self[LastWaveBottomClearanceKey.self] }
        set { self[LastWaveBottomClearanceKey.self] = newValue }
    }
}

// MARK: - Rounded Surface Background

/// Flat, theme-aware grouped-cell surface following the iOS Settings palette:
/// white cells on light gray (Light), charcoal cells on near-black (Dark),
/// graphite cells on pure black (AMOLED). No material blur or glass layers.
struct SurfaceBackground: View {
    var cornerRadius: CGFloat = 28
    var tint: Color? = nil
    var intensity: Double = 1.0
    var animated: Bool = false
    var elevation: Double = 1.0

    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(Self.baseFill(for: theme.mode))
            .overlay {
                if let tint {
                    shape.fill(tint.opacity((colorScheme == .light ? 0.055 : 0.10) * min(max(intensity, 0.4), 1.4)))
                }
            }
            .overlay(shape.strokeBorder(theme.hairlineBorder, lineWidth: 0.8))
            .shadow(
                color: .black.opacity((colorScheme == .light ? 0.07 : 0.26) * elevation),
                radius: 14 * elevation,
                x: 0,
                y: 6 * elevation
            )
    }

    private static func baseFill(for mode: ThemeMode) -> Color {
        switch mode {
        case .light: return .white
        case .dark: return Color(hex: 0x1C1C1E)
        case .amoled: return Color(hex: 0x141416)
        }
    }
}

extension View {
    /// Wraps the view in a flat, rounded grouped-card surface from the iOS Settings palette.
    func cardSurface(
        cornerRadius: CGFloat = 28,
        tint: Color? = nil,
        intensity: Double = 1.0,
        animated: Bool = false,
        elevation: Double = 1.0
    ) -> some View {
        self
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(
                SurfaceBackground(
                    cornerRadius: cornerRadius,
                    tint: tint,
                    intensity: intensity,
                    animated: animated,
                    elevation: elevation
                )
            )
    }

    /// Lighter inline capsule surface for chips, badges and small controls.
    func capsuleSurface(tint: Color? = nil, intensity: Double = 0.8) -> some View {
        self
            .clipShape(Capsule(style: .continuous))
            .background(
                SurfaceBackground(
                    cornerRadius: 999,
                    tint: tint,
                    intensity: intensity,
                    animated: false,
                    elevation: 0.35
                )
            )
    }
}

/// Reusable rounded surface container.
struct SurfaceCard<Content: View>: View {
    var cornerRadius: CGFloat = 28
    var padding: CGFloat = 16
    var tint: Color? = nil
    var animated: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .cardSurface(cornerRadius: cornerRadius, tint: tint, animated: animated)
    }
}

// MARK: - Liquid Glass Bar Chrome

/// Specular highlight + curved rim helper used exclusively by `LiquidGlassBarModifier`.
private struct GlassRimOverlay: View {
    let shape: RoundedRectangle
    let isDark: Bool

    var body: some View {
        ZStack {
            shape.strokeBorder(
                LinearGradient(
                    stops: isDark
                        ? [
                            .init(color: .white.opacity(0.56), location: 0.0),
                            .init(color: .white.opacity(0.20), location: 0.30),
                            .init(color: .white.opacity(0.08), location: 0.72),
                            .init(color: .black.opacity(0.22), location: 1.0),
                        ]
                        : [
                            .init(color: .white.opacity(0.95), location: 0.0),
                            .init(color: .white.opacity(0.38), location: 0.34),
                            .init(color: .white.opacity(0.12), location: 0.72),
                            .init(color: .black.opacity(0.07), location: 1.0),
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.85
            )

            shape.inset(by: 0.8)
                .stroke(Color.black.opacity(isDark ? 0.24 : 0.04), lineWidth: 0.8)
        }
        .allowsHitTesting(false)
    }
}

/// Liquid-Glass-style chrome reserved exclusively for the two floating bars
/// (the compact playback bar and the bottom navigation dock).
///
/// Five-layer physical emulation: frosted base, theme tint wash, top-light refraction + corner sheen,
/// specular rim + inset dark hairline, and ambient + accent-bloom shadows.
/// No Metal shader is referenced, and Reduce Transparency falls back to a solid grouped surface.
struct LiquidGlassBarModifier: ViewModifier {
    var cornerRadius: CGFloat = LastWaveRadius.card
    var enabled: Bool = true
    var tint: Color? = nil
    var tintOpacity: Double = 0.14
    /// Dynamic elevation: animate this from the caller so the shadow responds to playback/scroll state.
    var elevation: Double = 1.0
    /// Accent glow that fades in while audio is actively playing.
    var glowOpacity: Double = 0.0

    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark

        if enabled && !reduceTransparency {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint.opacity(isDark ? tintOpacity : tintOpacity * 0.78))
                        }
                        LinearGradient(
                            stops: isDark
                                ? [
                                    .init(color: .white.opacity(0.22), location: 0.0),
                                    .init(color: .white.opacity(0.03), location: 0.28),
                                    .init(color: .black.opacity(0.16), location: 1.0),
                                ]
                                : [
                                    .init(color: .white.opacity(0.42), location: 0.0),
                                    .init(color: .white.opacity(0.08), location: 0.34),
                                    .init(color: .black.opacity(0.04), location: 1.0),
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        RadialGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.14 : 0.36),
                                Color.white.opacity(0.0),
                            ],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: 220
                        )
                    }
                    .clipShape(shape)
                }
                .overlay(GlassRimOverlay(shape: shape, isDark: isDark))
                .shadow(
                    color: .black.opacity((isDark ? 0.42 : 0.13) * elevation),
                    radius: 22 * elevation,
                    x: 0,
                    y: 11 * elevation
                )
                .shadow(color: (tint ?? .black).opacity(glowOpacity), radius: 22, x: 0, y: 7)
                .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: elevation)
                .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: glowOpacity)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(theme.surface)
                        if let tint {
                            shape.fill(tint.opacity(isDark ? 0.10 : 0.06))
                        }
                    }
                    .clipShape(shape)
                }
                .overlay(
                    shape.strokeBorder(theme.isPureBlack ? Color.white.opacity(0.18) : theme.hairlineBorder, lineWidth: 0.8)
                )
                .shadow(
                    color: .black.opacity((isDark ? 0.30 : 0.08) * elevation),
                    radius: 14 * elevation,
                    x: 0,
                    y: 7 * elevation
                )
                .shadow(color: (tint ?? .black).opacity(glowOpacity * 0.6), radius: 14, x: 0, y: 4)
                .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: elevation)
                .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: glowOpacity)
        }
    }
}

extension View {
    /// Applies Liquid Glass chrome. Only the floating playback bar and navigation dock should use this.
    func liquidGlassBar(
        cornerRadius: CGFloat = LastWaveRadius.card,
        enabled: Bool = true,
        tint: Color? = nil,
        tintOpacity: Double = 0.14,
        elevation: Double = 1.0,
        glowOpacity: Double = 0.0
    ) -> some View {
        modifier(
            LiquidGlassBarModifier(
                cornerRadius: cornerRadius,
                enabled: enabled,
                tint: tint,
                tintOpacity: tintOpacity,
                elevation: elevation,
                glowOpacity: glowOpacity
            )
        )
    }

    func pressScaleFeedback(scale: CGFloat = 0.95) -> some View {
        buttonStyle(PressScaleButtonStyle(pressedScale: scale))
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressedScale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : pressedScale) : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
    }
}

// MARK: - Button Styles

struct SurfaceIconButtonStyle: ButtonStyle {
    var size: CGFloat = 44
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        SurfaceIconButtonBody(configuration: configuration, size: size, tint: tint)
    }

    private struct SurfaceIconButtonBody: View {
        let configuration: Configuration
        let size: CGFloat
        let tint: Color?
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let hitSide = max(size, 44)
            configuration.label
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .frame(width: size, height: size)
                .clipShape(Circle())
                .background(
                    SurfaceBackground(
                        cornerRadius: size / 2,
                        tint: tint ?? theme.accent,
                        intensity: 0.75,
                        animated: false,
                        elevation: 0.45
                    )
                )
                .frame(minWidth: hitSide, minHeight: hitSide)
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : 0.92) : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
    }
}

struct SurfaceCapsuleButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SurfaceCapsuleButtonBody(configuration: configuration, tint: tint, prominent: prominent)
    }

    private struct SurfaceCapsuleButtonBody: View {
        let configuration: Configuration
        let tint: Color?
        let prominent: Bool
        @Environment(ThemeController.self) private var theme
        @Environment(\.colorScheme) private var scheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = Capsule(style: .continuous)
            configuration.label
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(prominent ? theme.accent.contrastingForeground : theme.primaryText)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .clipShape(shape)
                .background {
                    if prominent {
                        ZStack {
                            shape.fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            shape.strokeBorder(Color.white.opacity(0.26), lineWidth: 0.8)
                        }
                        .shadow(color: theme.accent.opacity(scheme == .light ? 0.20 : 0.32), radius: 12, x: 0, y: 6)
                    } else {
                        SurfaceBackground(cornerRadius: 999, tint: tint ?? theme.accent, intensity: 0.75, animated: false, elevation: 0.35)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : 0.95) : 1.0)
                .opacity(configuration.isPressed ? 0.88 : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
    }
}

// MARK: - Small shared visual helpers

struct GlowText: View {
    let text: String
    var color: Color = .white
    var glow: Color = .white
    var radius: CGFloat = 12
    var font: Font = .system(.title3, weight: .bold)

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .shadow(color: glow.opacity(0.85), radius: radius * 0.4)
            .shadow(color: glow.opacity(0.55), radius: radius)
            .shadow(color: glow.opacity(0.3), radius: radius * 1.8)
    }
}

/// Equalizer-style animated bars used for "now playing" indicators.
struct PlayingBarsView: View {
    var isAnimating: Bool = true
    var color: Color = .white
    var barCount: Int = 4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let active = isAnimating && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 18.0, paused: !active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<barCount, id: \.self) { index in
                    let phase = Double(index) * 0.9
                    let wave = isAnimating ? (sin(t * 5.5 + phase) * 0.5 + 0.5) : 0.25
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: 4 + CGFloat(wave) * 12)
                }
            }
            .frame(height: 18, alignment: .bottom)
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth == .infinity ? widest : maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
