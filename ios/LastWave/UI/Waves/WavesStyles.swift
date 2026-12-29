import SwiftUI
import UIKit

// MARK: - LastWave Metrics & Colors (Clash-Projects/LastWave-iOS)

enum WavesMetrics {
    static let margin: CGFloat = 20
    static let gridGap: CGFloat = 16
    static let sectionGap: CGFloat = 32
    static let rowArtwork: CGFloat = 48
    static let cardArtwork: CGFloat = 160
    static let detailArtwork: CGFloat = 240
    static let minTapTarget: CGFloat = 44
    static let cardRadius: CGFloat = 28
    static let groupRadius: CGFloat = 24
    static let innerRadius: CGFloat = 6
    static let connectedGap: CGFloat = 2
    static let pageWidth: CGFloat = 920

    static func artworkRadius(for side: CGFloat) -> CGFloat {
        switch side {
        case ..<60: return 12
        case ..<200: return 20
        default: return 28
        }
    }
}

/// Neutral surface tokens faithful to `Clash-Projects/LastWave-iOS`:
/// the only color on screen comes from covers and quiet mood fields, while respecting Light / Dark / AMOLED.
@MainActor
struct WavesColors {
    let theme: ThemeController

    var background: Color {
        switch theme.mode {
        case .light: return Color(hex: 0xF6F6F8)
        case .dark: return Color(hex: 0x0C0C0E)
        case .amoled: return Color.black
        }
    }

    var card: Color {
        switch theme.mode {
        case .light: return Color.white
        case .dark: return Color(hex: 0x161619)
        case .amoled: return Color(hex: 0x121215)
        }
    }

    var control: Color {
        switch theme.mode {
        case .light: return Color(hex: 0xE9E9ED)
        case .dark: return Color(hex: 0x232328)
        case .amoled: return Color(hex: 0x1C1C22)
        }
    }

    var accent: Color {
        theme.mode == .light ? Color(hex: 0x17171A) : Color(hex: 0xF4F4F6)
    }

    var onAccent: Color {
        switch theme.mode {
        case .light: return Color.white
        case .dark: return Color(hex: 0x0C0C0E)
        case .amoled: return Color.black
        }
    }

    var primary: Color { theme.primaryText }
    var secondary: Color { theme.secondaryText }
    var hairline: Color { theme.hairlineBorder }
}

// MARK: - Typography Scale

enum WavesTextStyle: Sendable {
    case hero, display, title, section, number, button, label

    var font: Font {
        switch self {
        case .hero: return .system(size: 36, weight: .bold, design: .rounded)
        case .display: return .system(size: 32, weight: .bold, design: .rounded)
        case .title: return .system(.title3, design: .rounded).weight(.bold)
        case .section: return .system(.headline, design: .rounded).weight(.bold)
        case .number: return .system(.title2, design: .rounded).weight(.bold).monospacedDigit()
        case .button: return .system(.subheadline, design: .rounded).weight(.bold)
        case .label: return .system(.caption, design: .rounded).weight(.semibold)
        }
    }
}

extension View {
    func wavesFont(_ style: WavesTextStyle) -> some View {
        font(style.font)
    }
}

// MARK: - Surfaces & Real Liquid Glass (from LastWave-iOS DesignSystem)

struct WavesConnectedShape: InsettableShape {
    let isFirst: Bool
    let isLast: Bool
    var insetAmount: CGFloat = 0

    init(index: Int, count: Int, insetAmount: CGFloat = 0) {
        self.isFirst = count <= 1 || index <= 0
        self.isLast = count <= 1 || index >= count - 1
        self.insetAmount = insetAmount
    }

    func path(in rect: CGRect) -> Path {
        let large = max(0, WavesMetrics.groupRadius - insetAmount)
        let small = max(0, WavesMetrics.innerRadius - insetAmount)
        return UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? large : small,
            bottomLeadingRadius: isLast ? large : small,
            bottomTrailingRadius: isLast ? large : small,
            topTrailingRadius: isFirst ? large : small,
            style: .continuous
        )
        .path(in: rect.insetBy(dx: insetAmount, dy: insetAmount))
    }

    func inset(by amount: CGFloat) -> WavesConnectedShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

extension View {
    func wavesCard(padding: CGFloat = 20) -> some View {
        modifier(WavesCardModifier(padding: padding))
    }

    func wavesConnectedRow(index: Int, count: Int, isCurrent: Bool = false) -> some View {
        modifier(WavesConnectedRowModifier(index: index, count: count, isCurrent: isCurrent))
    }

    /// Real iOS 26 Liquid Glass for floating surfaces (`Glass.swift`), falling back cleanly before iOS 26.
    @ViewBuilder
    func wavesLiquidGlass(or fallback: Color, variant: GlassStyleVariant = .regular) -> some View {
        realLiquidGlass(in: Capsule(style: .continuous), variant: variant, tint: nil, interactive: true, fallbackColor: fallback)
    }
}

private struct WavesCardModifier: ViewModifier {
    let padding: CGFloat
    @Environment(ThemeController.self) private var theme

    func body(content: Content) -> some View {
        let c = WavesColors(theme: theme)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(c.card, in: RoundedRectangle(cornerRadius: WavesMetrics.cardRadius, style: .continuous))
    }
}

private struct WavesConnectedRowModifier: ViewModifier {
    let index: Int
    let count: Int
    let isCurrent: Bool
    @Environment(ThemeController.self) private var theme

    func body(content: Content) -> some View {
        let c = WavesColors(theme: theme)
        let shape = WavesConnectedShape(index: index, count: count)
        let fill = isCurrent ? c.control : c.card
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(fill, in: shape)
            .clipShape(shape)
    }
}

// MARK: - Section Title & Quiet Field

struct WavesSectionTitle: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let c = WavesColors(theme: theme)
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .wavesFont(.section)
                .foregroundStyle(c.primary)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .wavesFont(.label)
                    .foregroundStyle(c.secondary)
                    .frame(minHeight: WavesMetrics.minTapTarget)
            }
        }
    }
}

struct WavesQuietField: View {
    let color: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let near = scheme == .dark ? color.mixed(with: .black, fraction: 0.45) : color.mixed(with: .white, fraction: 0.75)
        let far = scheme == .dark ? color.mixed(with: .black, fraction: 0.65) : color.mixed(with: .white, fraction: 0.55)
        LinearGradient(colors: [near, far], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Button Styles (Waves Design System)

struct WavesPillStyle: ButtonStyle {
    var isProminent = true
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isProminent: isProminent, fillsWidth: fillsWidth)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let isProminent: Bool
        let fillsWidth: Bool
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let c = WavesColors(theme: theme)
            configuration.label
                .wavesFont(.button)
                .foregroundStyle(isProminent ? c.onAccent : c.primary)
                .padding(.horizontal, 22)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 50)
                .background(
                    isProminent ? c.accent : c.control,
                    in: RoundedRectangle(cornerRadius: configuration.isPressed ? 16 : 25, style: .continuous)
                )
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: configuration.isPressed)
        }
    }
}

struct WavesCircleStyle: ButtonStyle {
    var side: CGFloat = 44
    var isProminent = false
    var isGlass = false
    var glassVariant: GlassStyleVariant = .regular

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, side: side, isProminent: isProminent, isGlass: isGlass, glassVariant: glassVariant)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let side: CGFloat
        let isProminent: Bool
        let isGlass: Bool
        let glassVariant: GlassStyleVariant
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let c = WavesColors(theme: theme)
            let symbol = configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: side * 0.4, weight: .semibold))
                .foregroundStyle(isProminent ? c.onAccent : c.primary)
                .frame(width: side, height: side)
            let fill = isProminent ? c.accent : c.control
            Group {
                if isGlass {
                    symbol.wavesLiquidGlass(or: fill, variant: glassVariant)
                } else {
                    symbol.background(fill, in: Circle())
                }
            }
            .frame(minWidth: WavesMetrics.minTapTarget, minHeight: WavesMetrics.minTapTarget)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !isGlass && !reduceMotion ? 0.95 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: configuration.isPressed)
        }
    }
}

struct WavesSegments<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = WavesColors(theme: theme)
        HStack(spacing: WavesMetrics.connectedGap) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                let isOn = option == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { selection = option }
                } label: {
                    Text(title(option))
                        .wavesFont(.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .foregroundStyle(isOn ? c.onAccent : c.primary)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: WavesMetrics.minTapTarget)
                        .background(isOn ? c.accent : c.control, in: shape(at: index, isOn: isOn))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func shape(at index: Int, isOn: Bool) -> UnevenRoundedRectangle {
        let leading: CGFloat = isOn || index == 0 ? 22 : WavesMetrics.innerRadius
        let trailing: CGFloat = isOn || index == options.count - 1 ? 22 : WavesMetrics.innerRadius
        return UnevenRoundedRectangle(
            topLeadingRadius: leading,
            bottomLeadingRadius: leading,
            bottomTrailingRadius: trailing,
            topTrailingRadius: trailing,
            style: .continuous
        )
    }
}

// MARK: - Artwork Luminance Palette (Waves Player & Poster)

enum WavesCoverFrost {
    static let veil: Double = 0.65
    static let strength: Double = 0.70
}

struct WavesArtworkColors: Sendable, Equatable {
    let colors: [Color.Resolved]

    static let neutral = WavesArtworkColors(colors: [
        Color.Resolved(red: 0.25, green: 0.25, blue: 0.28),
        Color.Resolved(red: 0.16, green: 0.16, blue: 0.19),
        Color.Resolved(red: 0.10, green: 0.10, blue: 0.12),
    ])

    init(colors: [Color.Resolved]) {
        self.colors = colors
    }

    init(meshColors: [Color]) {
        if meshColors.count >= 4 {
            let picked = [meshColors[1], meshColors[3], meshColors[5]].map {
                let ui = UIColor($0)
                var r: CGFloat = 0.25, g: CGFloat = 0.25, b: CGFloat = 0.28, a: CGFloat = 1
                ui.getRed(&r, green: &g, blue: &b, alpha: &a)
                return Color.Resolved(red: Float(r), green: Float(g), blue: Float(b))
            }
            self.colors = picked
        } else {
            self.colors = Self.neutral.colors
        }
    }

    func background(for scheme: ColorScheme, amoled: Bool) -> [Color] {
        if amoled {
            return colors.prefix(3).enumerated().map { idx, c in
                let cap: Float = idx == 0 ? 0.035 : (idx == 1 ? 0.015 : 0.0)
                return Color(c.wavesLimited(to: 0...cap))
            }
        }
        let limits: [ClosedRange<Float>] = scheme == .dark
            ? [0...0.05, 0...0.035, 0...0.015]
            : [0.6...1, 0.7...1, 0.8...1]
        return zip(colors, limits).map { Color($0.wavesLimited(to: $1)) }
    }

    func surface(for scheme: ColorScheme, amoled: Bool) -> Color {
        if amoled { return Color(colors[0].wavesLimited(to: 0...0.02)) }
        return Color(colors[0].wavesLimited(to: scheme == .dark ? 0...0.03 : 0.8...1))
    }

    var poster: [Color] {
        let sorted = colors.sorted { $0.wavesChroma > $1.wavesChroma }
        let main = sorted.first ?? colors[0]
        let second = sorted.dropFirst().first ?? main
        return [
            Color(main.wavesLimited(to: 0.05...0.10)),
            Color(second.wavesLimited(to: 0.02...0.05)),
            Color(main.wavesLimited(to: 0.006...0.016)),
        ]
    }
}

private extension Color.Resolved {
    var wavesLuminance: Float {
        0.2126 * linearRed + 0.7152 * linearGreen + 0.0722 * linearBlue
    }

    var wavesChroma: Float {
        max(red, green, blue) - min(red, green, blue)
    }

    func wavesLimited(to range: ClosedRange<Float>) -> Color.Resolved {
        let lum = wavesLuminance
        if lum > range.upperBound, lum > 0.0001 {
            let f = range.upperBound / lum
            return Color.Resolved(colorSpace: .sRGBLinear, red: linearRed * f, green: linearGreen * f, blue: linearBlue * f)
        }
        guard lum < range.lowerBound, lum < 0.9999 else { return self }
        let white = (range.lowerBound - lum) / (1 - lum)
        return Color.Resolved(
            colorSpace: .sRGBLinear,
            red: linearRed + (1 - linearRed) * white,
            green: linearGreen + (1 - linearGreen) * white,
            blue: linearBlue + (1 - linearBlue) * white
        )
    }
}

// MARK: - Waves Ripple SeekBar

struct WavesRippleSeekBar: View {
    let positionMs: Int64
    let durationMs: Int64
    let qualityLabel: String?
    let onTapQuality: () -> Void
    let isPlaying: Bool
    @Binding var isScrubbing: Bool
    @Binding var scrubPositionMs: Double
    let onSeek: (Int64) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let safeDuration = max(durationMs, 1)
        let current = isScrubbing ? scrubPositionMs : Double(max(positionMs, 0))
        let fraction = min(max(current / Double(safeDuration), 0), 1)
        let elapsed = Int64(max(0, current))
        let remaining = max(0, durationMs - elapsed)
        let animateWave = isPlaying && !isScrubbing && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled

        VStack(spacing: 4) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animateWave)) { timeline in
                let phase = animateWave ? timeline.date.timeIntervalSinceReferenceDate * 4.0 : 0.0
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 1)
                    let midY = proxy.size.height / 2
                    let filledX = width * CGFloat(fraction)
                    let knobDiameter: CGFloat = isScrubbing ? 18 : 12
                    let knobX = max(0, min(width - knobDiameter, filledX - knobDiameter / 2))

                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.18))
                            .frame(height: 3)
                            .position(x: width / 2, y: midY)

                        Canvas { ctx, size in
                            guard filledX > 1 else { return }
                            var path = Path()
                            let step: CGFloat = 2
                            let amp: CGFloat = animateWave ? 2.6 : 0
                            let wavelength: CGFloat = 28
                            var x: CGFloat = 0
                            var started = false
                            while x <= filledX {
                                let taper = min(1.0, min(x, max(0, filledX - x)) / 10.0)
                                let y = size.height / 2 + amp * taper * sin((x / wavelength) * .pi * 2 + CGFloat(phase))
                                if !started {
                                    path.move(to: CGPoint(x: x, y: y))
                                    started = true
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                                x += step
                            }
                            if x - step < filledX {
                                path.addLine(to: CGPoint(x: filledX, y: size.height / 2))
                            }
                            ctx.stroke(
                                path,
                                with: .foreground,
                                style: StrokeStyle(lineWidth: isScrubbing ? 4.5 : 3.5, lineCap: .round, lineJoin: .round)
                            )
                        }
                        .foregroundStyle(Color.primary)

                        Circle()
                            .fill(Color.primary)
                            .frame(width: knobDiameter, height: knobDiameter)
                            .offset(x: knobX)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                isScrubbing = true
                                let f = min(max(value.location.x / width, 0), 1)
                                scrubPositionMs = Double(durationMs) * Double(f)
                            }
                            .onEnded { value in
                                let f = min(max(value.location.x / width, 0), 1)
                                let target = Int64(Double(durationMs) * Double(f))
                                scrubPositionMs = Double(target)
                                onSeek(target)
                            }
                    )
                }
            }
            .frame(height: 44)
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(Self.clockText(elapsed)) of \(Self.clockText(durationMs))")
            .accessibilityAdjustableAction { direction in
                let delta: Int64 = direction == .increment ? 10_000 : -10_000
                let raw = positionMs + delta
                let target = durationMs > 0 ? max(0, min(durationMs, raw)) : max(0, raw)
                onSeek(target)
            }

            HStack(spacing: 8) {
                Text(Self.clockText(elapsed))
                    .foregroundStyle(Color.primary.opacity(0.72))
                Spacer()
                if let qualityLabel {
                    Button(action: onTapQuality) {
                        Text(qualityLabel)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.primary.opacity(0.78))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.10), in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text(durationMs > 0 ? "-\(Self.clockText(remaining))" : "--:--")
                    .foregroundStyle(Color.primary.opacity(0.72))
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
        }
    }

    private static func clockText(_ ms: Int64) -> String {
        let sec = max(0, ms / 1000)
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }
}