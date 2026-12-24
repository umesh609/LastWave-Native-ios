import SwiftUI

// MARK: - Refraction Layer (Metal Shader)

/// Refractive glass sheet rendered with the custom `.metal` layer effect.
/// The sheet's gradient blobs are warped near the rounded rim, producing an
/// Apple-style "Liquid Glass" lensing band with chromatic dispersion + specular rim.
struct RefractiveGlassSheet: View {
    var cornerRadius: CGFloat = 28
    var strength: Float = 14
    var animated: Bool = false
    var tint: SIMD3<Float> = SIMD3<Float>(0.55, 0.70, 1.0)
    var opacity: Double = 0.9

    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !(animated && theme.animatedBackdrop))) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                let w = max(proxy.size.width, 1)
                let h = max(proxy.size.height, 1)
                let radius = min(Float(min(w, h) * 0.45), Float(cornerRadius))
                let isLight = colorScheme == .light

                ZStack {
                    // Light ribbons that the shader refracts at the rim.
                    LinearGradient(
                        colors: [
                            theme.accent.opacity(isLight ? 0.30 : 0.42),
                            .white.opacity(isLight ? 0.55 : 0.16),
                            theme.accentSecondary.opacity(isLight ? 0.24 : 0.34),
                            theme.accent.opacity(isLight ? 0.20 : 0.26)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(Color.white.opacity(isLight ? 0.55 : 0.22))
                        .frame(width: w * 0.55, height: w * 0.55)
                        .blur(radius: w * 0.12)
                        .offset(x: -w * 0.22, y: -h * 0.30)
                    Capsule()
                        .fill(theme.palette.tertiary.opacity(isLight ? 0.32 : 0.38))
                        .frame(width: w * 0.85, height: h * 0.28)
                        .blur(radius: w * 0.10)
                        .rotationEffect(.degrees(-24))
                        .offset(x: w * 0.20, y: h * 0.22)
                }
                .frame(width: w, height: h)
                .layerEffect(
                    ShaderLibrary.default.lwGlassRefraction(
                        .float2(Float(w), Float(h)),
                        .float(Float(t)),
                        .float(strength * Float(max(0.4, theme.glassStrength))),
                        .float(radius),
                        .float3(tint.x, tint.y, tint.z)
                    ),
                    maxSampleOffset: CGSize(width: 28, height: 28)
                )
            }
        }
        .opacity(opacity)
        .allowsHitTesting(false)
    }
}

/// Slow liquid light caustics for hero artwork and Now Playing cards.
struct LiquidSheenOverlay: View {
    var intensity: Float = 0.8
    var cornerRadius: CGFloat = 32

    @Environment(ThemeController.self) private var theme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !theme.animatedBackdrop)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                let w = max(proxy.size.width, 1)
                let h = max(proxy.size.height, 1)
                Color.white.opacity(0.02)
                    .frame(width: w, height: h)
                    .layerEffect(
                        ShaderLibrary.default.lwLiquidSheen(
                            .float2(Float(w), Float(h)),
                            .float(Float(t)),
                            .float(intensity)
                        ),
                        maxSampleOffset: CGSize(width: 8, height: 8)
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .allowsHitTesting(false)
        .blendMode(.plusLighter)
    }
}

// MARK: - Glass Surface Background

/// `.ultraThinMaterial` base + Metal refraction band + hairline + soft elevation.
struct GlassSurfaceBackground: View {
    var cornerRadius: CGFloat = 28
    var tint: Color? = nil
    var intensity: Double = 1.0
    var animated: Bool = false
    var elevation: Double = 1.0

    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let tintRGB = (tint ?? theme.accent).resolvedRGB(in: colorScheme)

        ZStack {
            shape.fill(.ultraThinMaterial)
            if theme.isPureBlack {
                shape.fill(Color.white.opacity(0.035))
            }
            RefractiveGlassSheet(
                cornerRadius: cornerRadius,
                strength: Float(13 * intensity),
                animated: animated,
                tint: tintRGB,
                opacity: colorScheme == .light ? 0.55 : 0.72
            )
            .clipShape(shape)
            if let tint {
                shape.fill(tint.opacity(colorScheme == .light ? 0.10 : 0.14))
            }
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .light ? 0.42 : 0.16),
                        Color.white.opacity(0.0),
                        Color.black.opacity(colorScheme == .light ? 0.03 : 0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .light ? 0.85 : 0.42),
                        Color.white.opacity(colorScheme == .light ? 0.20 : 0.08),
                        theme.accent.opacity(colorScheme == .light ? 0.28 : 0.24)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        }
        .compositingGroup()
        .shadow(color: .black.opacity((colorScheme == .light ? 0.10 : 0.38) * elevation), radius: 22 * elevation, x: 0, y: 10 * elevation)
    }
}

extension View {
    /// Wraps the view in a Liquid Glass panel (`.ultraThinMaterial` + Metal refraction).
    func liquidGlass(
        cornerRadius: CGFloat = 28,
        tint: Color? = nil,
        intensity: Double = 1.0,
        animated: Bool = false,
        elevation: Double = 1.0
    ) -> some View {
        self
            .background(
                GlassSurfaceBackground(
                    cornerRadius: cornerRadius,
                    tint: tint,
                    intensity: intensity,
                    animated: animated,
                    elevation: elevation
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Lighter inline glass capsule for chips, badges and small controls.
    func glassCapsule(tint: Color? = nil, intensity: Double = 0.8) -> some View {
        self
            .background(
                GlassSurfaceBackground(
                    cornerRadius: 999,
                    tint: tint,
                    intensity: intensity,
                    animated: false,
                    elevation: 0.45
                )
            )
            .clipShape(Capsule(style: .continuous))
    }
}

/// Reusable Liquid Glass container.
struct LiquidGlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 28
    var padding: CGFloat = 16
    var tint: Color? = nil
    var animated: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .liquidGlass(cornerRadius: cornerRadius, tint: tint, animated: animated)
    }
}

// MARK: - Button Styles

struct GlassIconButtonStyle: ButtonStyle {
    var size: CGFloat = 44
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        GlassIconButtonBody(configuration: configuration, size: size, tint: tint)
    }

    private struct GlassIconButtonBody: View {
        let configuration: Configuration
        let size: CGFloat
        let tint: Color?
        @Environment(ThemeController.self) private var theme

        var body: some View {
            configuration.label
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .frame(width: size, height: size)
                .background(
                    GlassSurfaceBackground(
                        cornerRadius: size / 2,
                        tint: tint ?? theme.accent,
                        intensity: 0.75,
                        animated: false,
                        elevation: 0.5
                    )
                )
                .clipShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
                .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
        }
    }
}

struct GlassCapsuleButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        GlassCapsuleButtonBody(configuration: configuration, tint: tint, prominent: prominent)
    }

    private struct GlassCapsuleButtonBody: View {
        let configuration: Configuration
        let tint: Color?
        let prominent: Bool
        @Environment(ThemeController.self) private var theme
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let shape = Capsule(style: .continuous)
            configuration.label
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(prominent ? Color.white : theme.primaryText)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background {
                    if prominent {
                        ZStack {
                            shape.fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            RefractiveGlassSheet(cornerRadius: 999, strength: 8, animated: false, opacity: 0.45)
                                .clipShape(shape)
                        }
                        .shadow(color: theme.accent.opacity(scheme == .light ? 0.28 : 0.45), radius: 14, x: 0, y: 8)
                    } else {
                        GlassSurfaceBackground(cornerRadius: 999, tint: tint ?? theme.accent, intensity: 0.75, animated: false, elevation: 0.5)
                    }
                }
                .clipShape(shape)
                .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
                .opacity(configuration.isPressed ? 0.9 : 1.0)
                .animation(.spring(response: 0.26, dampingFraction: 0.72), value: configuration.isPressed)
        }
    }
}

// MARK: - Small shared visual helpers

struct GlowText: View {
    let text: String
    var color: Color = .white
    var glow: Color = .white
    var radius: CGFloat = 12
    var font: Font = .system(.title3, design: .rounded, weight: .bold)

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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 18.0, paused: !isAnimating)) { timeline in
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
