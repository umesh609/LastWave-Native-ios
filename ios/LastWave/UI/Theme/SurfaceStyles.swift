import SwiftUI

// MARK: - Rounded Surface Background

/// Flat, theme-aware card surface: solid fill, optional tint wash, hairline border
/// and a soft elevation shadow. No material blur or Metal shader layers.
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
                    shape.fill(tint.opacity((colorScheme == .light ? 0.07 : 0.12) * min(max(intensity, 0.4), 1.4)))
                }
            }
            .overlay(shape.strokeBorder(theme.hairline, lineWidth: 0.8))
            .shadow(
                color: .black.opacity((colorScheme == .light ? 0.08 : 0.28) * elevation),
                radius: 14 * elevation,
                x: 0,
                y: 6 * elevation
            )
    }

    private static func baseFill(for mode: ThemeMode) -> Color {
        switch mode {
        case .light: return Color.white.opacity(0.94)
        case .dark: return Color(hex: 0x141827).opacity(0.94)
        case .amoled: return Color(hex: 0x0C0E16)
        }
    }
}

extension View {
    /// Wraps the view in a flat, rounded themed panel.
    func cardSurface(
        cornerRadius: CGFloat = 28,
        tint: Color? = nil,
        intensity: Double = 1.0,
        animated: Bool = false,
        elevation: Double = 1.0
    ) -> some View {
        self
            .background(
                SurfaceBackground(
                    cornerRadius: cornerRadius,
                    tint: tint,
                    intensity: intensity,
                    animated: animated,
                    elevation: elevation
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Lighter inline capsule surface for chips, badges and small controls.
    func capsuleSurface(tint: Color? = nil, intensity: Double = 0.8) -> some View {
        self
            .background(
                SurfaceBackground(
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

        var body: some View {
            configuration.label
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .frame(width: size, height: size)
                .background(
                    SurfaceBackground(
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
                            shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                        }
                        .shadow(color: theme.accent.opacity(scheme == .light ? 0.24 : 0.38), radius: 12, x: 0, y: 6)
                    } else {
                        SurfaceBackground(cornerRadius: 999, tint: tint ?? theme.accent, intensity: 0.75, animated: false, elevation: 0.5)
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
