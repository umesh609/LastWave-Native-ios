import SwiftUI

// MARK: - Wave Signature Metrics & Tokens

/// Layout radii and spacing derived from the Wave Signature connected-card design system.
/// Pure SwiftUI flat/tonal surfaces only (zero Material / blur / shaders).
enum WaveMetrics {
    static let cardRadius: CGFloat = 28
    static let groupRadius: CGFloat = 24
    static let innerRadius: CGFloat = 6
    static let rowGap: CGFloat = 3

    static func artworkRadius(for side: CGFloat) -> CGFloat {
        max(8, min(28, side * 0.14))
    }
}

/// Tonal color tokens adapting seamlessly across Light, Dark, and Pure Black AMOLED
/// for every one of LastWave's 19 color palettes.
@MainActor
struct WaveColors {
    let theme: ThemeController

    var background: Color {
        switch theme.mode {
        case .light: return Color(hex: 0xF4F5F9)
        case .dark: return Color(hex: 0x0F1014)
        case .amoled: return Color.black
        }
    }

    var card: Color {
        switch theme.mode {
        case .light: return Color.white
        case .dark: return Color(hex: 0x1A1C23)
        case .amoled: return Color(hex: 0x121318)
        }
    }

    var control: Color {
        switch theme.mode {
        case .light: return Color(hex: 0xEAECEF)
        case .dark: return Color(hex: 0x252834)
        case .amoled: return Color(hex: 0x1B1D26)
        }
    }

    var elevatedTonal: Color {
        card.mixed(with: accent, fraction: theme.mode == .light ? 0.08 : 0.13)
    }

    var accent: Color { theme.accent }
    var onAccent: Color { theme.accent.contrastingForeground }
    var accentText: Color { theme.readableAccent(against: card) }
    var accentOnBackground: Color { theme.readableAccent(against: background) }
    var secondary: Color { theme.secondaryText }
    var primary: Color { theme.primaryText }
    var hairline: Color { theme.hairlineBorder }
}

// MARK: - Typography Scale

enum WaveTextStyle: Sendable {
    case displayHero
    case pageTitle
    case sectionTitle
    case shelfHeading
    case cardTitle
    case rowTitle
    case rowSubtitle
    case chipLabel
    case badge
    case statValue
    case clock

    var font: Font {
        switch self {
        case .displayHero: return .system(size: 34, weight: .heavy, design: .rounded)
        case .pageTitle: return .system(size: 30, weight: .heavy, design: .rounded)
        case .sectionTitle: return .system(.title3, design: .rounded).weight(.bold)
        case .shelfHeading: return .system(.headline, design: .rounded).weight(.bold)
        case .cardTitle: return .system(.subheadline, design: .rounded).weight(.bold)
        case .rowTitle: return .system(.subheadline, design: .default).weight(.semibold)
        case .rowSubtitle: return .system(.caption, design: .default).weight(.medium)
        case .chipLabel: return .system(.caption, design: .rounded).weight(.bold)
        case .badge: return .system(size: 10, weight: .heavy, design: .rounded)
        case .statValue: return .system(size: 28, weight: .heavy, design: .rounded).monospacedDigit()
        case .clock: return .system(.caption2, design: .default).weight(.semibold).monospacedDigit()
        }
    }
}

extension View {
    func waveFont(_ style: WaveTextStyle) -> some View {
        font(style.font)
    }
}

// MARK: - Connected Row Geometry

/// Produces asymmetric rounded corners for stacked Material-expressive connected cards:
/// outer ends use `groupRadius` (24 pt) while touching edges use `innerRadius` (6 pt).
struct WaveConnectedShape: InsettableShape {
    let index: Int
    let count: Int
    let outerRadius: CGFloat
    let innerRadius: CGFloat
    var insetAmount: CGFloat = 0

    init(
        index: Int,
        count: Int,
        outerRadius: CGFloat = WaveMetrics.groupRadius,
        innerRadius: CGFloat = WaveMetrics.innerRadius,
        insetAmount: CGFloat = 0
    ) {
        self.index = index
        self.count = count
        self.outerRadius = outerRadius
        self.innerRadius = innerRadius
        self.insetAmount = insetAmount
    }

    private var topRadius: CGFloat {
        let base: CGFloat = (count <= 1 || index <= 0) ? outerRadius : innerRadius
        return max(0, base - insetAmount)
    }

    private var bottomRadius: CGFloat {
        let base: CGFloat = (count <= 1 || index >= count - 1) ? outerRadius : innerRadius
        return max(0, base - insetAmount)
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        return UnevenRoundedRectangle(
            topLeadingRadius: topRadius,
            bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: bottomRadius,
            topTrailingRadius: topRadius,
            style: .continuous
        )
        .path(in: insetRect)
    }

    func inset(by amount: CGFloat) -> WaveConnectedShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

extension View {
    /// Wraps a row inside a connected card cell with tonal surface fill and asymmetric corners.
    func waveConnectedRow(
        index: Int,
        count: Int,
        horizontalPadding: CGFloat = 14,
        verticalPadding: CGFloat = 10,
        tint: Color? = nil,
        isHighlighted: Bool = false
    ) -> some View {
        modifier(
            WaveConnectedRowModifier(
                index: index,
                count: count,
                horizontalPadding: horizontalPadding,
                verticalPadding: verticalPadding,
                tint: tint,
                isHighlighted: isHighlighted
            )
        )
    }

    /// Flat tonal card surface matching Wave Signature's 28 pt continuous corners.
    func waveCard(padding: CGFloat = 16, radius: CGFloat = WaveMetrics.cardRadius, tint: Color? = nil) -> some View {
        modifier(WaveCardModifier(padding: padding, radius: radius, tint: tint))
    }
}

private struct WaveConnectedRowModifier: ViewModifier {
    let index: Int
    let count: Int
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let tint: Color?
    let isHighlighted: Bool

    @Environment(ThemeController.self) private var theme

    func body(content: Content) -> some View {
        let tokens = WaveColors(theme: theme)
        let shape = WaveConnectedShape(index: index, count: count)
        let baseFill: Color = {
            if isHighlighted {
                return tokens.card.mixed(with: tint ?? tokens.accent, fraction: theme.isDark ? 0.18 : 0.11)
            }
            if let tint {
                return tokens.card.mixed(with: tint, fraction: theme.isDark ? 0.10 : 0.06)
            }
            return tokens.card
        }()

        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                shape
                    .fill(baseFill)
                    .overlay(
                        shape.strokeBorder(
                            isHighlighted ? (tint ?? tokens.accent).opacity(0.38) : tokens.hairline,
                            lineWidth: isHighlighted ? 1.0 : 0.65
                        )
                    )
            )
            .clipShape(shape)
    }
}

private struct WaveCardModifier: ViewModifier {
    let padding: CGFloat
    let radius: CGFloat
    let tint: Color?

    @Environment(ThemeController.self) private var theme

    func body(content: Content) -> some View {
        let tokens = WaveColors(theme: theme)
        let fillColor: Color = {
            guard let tint else { return tokens.card }
            return tokens.card.mixed(with: tint, fraction: theme.isDark ? 0.14 : 0.08)
        }()

        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                tint != nil ? (tint ?? tokens.accent).opacity(0.24) : tokens.hairline,
                                lineWidth: 0.75
                            )
                    )
            )
            .shadow(color: .black.opacity(theme.isDark ? 0.24 : 0.05), radius: 14, x: 0, y: 6)
    }
}

// MARK: - Section Titles & Segmented Tabs

struct WaveSectionTitle: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(ThemeController.self) private var theme

    var body: some View {
        let tokens = WaveColors(theme: theme)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .waveFont(.sectionTitle)
                    .foregroundStyle(tokens.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .waveFont(.rowSubtitle)
                        .foregroundStyle(tokens.secondary)
                }
            }
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .waveFont(.chipLabel)
                        .foregroundStyle(tokens.accentOnBackground)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Capsule(style: .continuous).fill(tokens.control))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.94)
            }
        }
    }
}

struct WaveSegments<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var symbol: ((Option) -> String?)? = nil

    @Namespace private var segmentNS
    @Environment(ThemeController.self) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tokens = WaveColors(theme: theme)
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(options) { option in
                    let isSelected = selection == option
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            selection = option
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if let sym = symbol?(option) {
                                Image(systemName: sym)
                                    .font(.system(size: 12, weight: .bold))
                            }
                            Text(label(option))
                                .waveFont(.chipLabel)
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? tokens.onAccent : tokens.secondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(tokens.accent)
                                    .matchedGeometryEffect(id: "waveSegmentActive", in: segmentNS)
                            } else {
                                Capsule(style: .continuous)
                                    .fill(tokens.control)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .pressScaleFeedback(scale: 0.95)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(2)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - Button Styles

struct WavePillStyle: ButtonStyle {
    var isProminent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        WavePillBody(configuration: configuration, isProminent: isProminent)
    }

    private struct WavePillBody: View {
        let configuration: Configuration
        let isProminent: Bool
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let tokens = WaveColors(theme: theme)
            configuration.label
                .waveFont(.chipLabel)
                .foregroundStyle(isProminent ? tokens.onAccent : tokens.primary)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(
                    Capsule(style: .continuous)
                        .fill(isProminent ? tokens.accent : tokens.control)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isProminent ? Color.clear : tokens.hairline, lineWidth: 0.7)
                )
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : 0.96) : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
    }
}

struct WaveChipStyle: ButtonStyle {
    var isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        WaveChipBody(configuration: configuration, isSelected: isSelected)
    }

    private struct WaveChipBody: View {
        let configuration: Configuration
        let isSelected: Bool
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let tokens = WaveColors(theme: theme)
            configuration.label
                .waveFont(.chipLabel)
                .foregroundStyle(isSelected ? tokens.onAccent : tokens.primary)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isSelected ? tokens.accent : tokens.control)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isSelected ? Color.clear : tokens.hairline, lineWidth: 0.65)
                )
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : 0.96) : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
    }
}

struct WaveCircleStyle: ButtonStyle {
    var side: CGFloat = 46
    var isProminent: Bool = false
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        WaveCircleBody(configuration: configuration, side: side, isProminent: isProminent, tint: tint)
    }

    private struct WaveCircleBody: View {
        let configuration: Configuration
        let side: CGFloat
        let isProminent: Bool
        let tint: Color?
        @Environment(ThemeController.self) private var theme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let tokens = WaveColors(theme: theme)
            let activeTint = tint ?? tokens.accent
            configuration.label
                .foregroundStyle(isProminent ? activeTint.contrastingForeground : tokens.primary)
                .frame(width: side, height: side)
                .background(
                    Circle()
                        .fill(isProminent ? activeTint : tokens.control)
                )
                .overlay(
                    Circle()
                        .strokeBorder(isProminent ? Color.white.opacity(0.22) : tokens.hairline, lineWidth: 0.75)
                )
                .shadow(color: isProminent ? activeTint.opacity(0.32) : .clear, radius: 12, x: 0, y: 6)
                .frame(minWidth: max(side, 44), minHeight: max(side, 44))
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : 0.92) : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
    }
}

// MARK: - Progress Line & Expressive Seek Bar

/// Compact capsule edge-to-edge progress indicator used inside Wave MiniPlayer.
struct WaveProgressLine: View {
    let progress: CGFloat
    let accent: Color
    let trackColor: Color
    var isPlaying: Bool = true

    var body: some View {
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let clamped = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(trackColor)
                    .frame(height: 3)
                Capsule(style: .continuous)
                    .fill(accent)
                    .frame(width: max(clamped > 0 ? 3 : 0, w * clamped), height: 3)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 4)
        .opacity(isPlaying ? 1.0 : 0.72)
    }
}

/// Interactive Wave Signature seek bar featuring an oscillating wave along the played segment
/// while playing (automatically falling back to a calm straight line when paused, scrubbing, or Reduce Motion).
struct WaveSeekBar: View {
    let positionMs: Int64
    let durationMs: Int64
    let accent: Color
    let onSeek: (Int64) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var isScrubbing: Bool
    @Binding var scrubPositionMs: Double
    let isPlaying: Bool

    var body: some View {
        let safeDuration = max(durationMs, 1)
        let current = isScrubbing ? scrubPositionMs : Double(max(positionMs, 0))
        let fraction = min(max(current / Double(safeDuration), 0), 1)
        let elapsed = Int64(max(0, current))
        let remaining = max(0, durationMs - elapsed)
        let animateWave = isPlaying && !isScrubbing && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled

        VStack(spacing: 5) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !animateWave)) { timeline in
                let phase = animateWave ? timeline.date.timeIntervalSinceReferenceDate * 4.2 : 0.0
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 1)
                    let midY = proxy.size.height / 2
                    let filledX = width * CGFloat(fraction)
                    let thumbDiameter: CGFloat = isScrubbing ? 18 : 13
                    let thumbX = max(0, min(width - thumbDiameter, filledX - thumbDiameter / 2))

                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.24))
                            .frame(height: 4)
                            .position(x: width / 2, y: midY)

                        Canvas { ctx, size in
                            guard filledX > 1 else { return }
                            var path = Path()
                            let step: CGFloat = 2
                            let amplitude: CGFloat = animateWave ? 2.4 : 0
                            let wavelength: CGFloat = 26
                            var x: CGFloat = 0
                            var first = true
                            while x <= filledX {
                                let taper = min(1.0, min(x, max(0, filledX - x)) / 10.0)
                                let y = size.height / 2 + amplitude * taper * sin((x / wavelength) * .pi * 2 + CGFloat(phase))
                                if first {
                                    path.move(to: CGPoint(x: x, y: y))
                                    first = false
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
                                with: .color(accent),
                                style: StrokeStyle(lineWidth: isScrubbing ? 5.5 : 4.2, lineCap: .round, lineJoin: .round)
                            )
                        }

                        Circle()
                            .fill(Color.white)
                            .frame(width: thumbDiameter, height: thumbDiameter)
                            .shadow(color: Color.black.opacity(0.32), radius: 4, x: 0, y: 1)
                            .shadow(color: accent.opacity(isScrubbing ? 0.65 : 0.30), radius: isScrubbing ? 8 : 4, x: 0, y: 0)
                            .offset(x: thumbX)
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
            .accessibilityValue("\(Self.formatTime(elapsed)) of \(Self.formatTime(durationMs))")
            .accessibilityAdjustableAction { direction in
                let delta: Int64
                switch direction {
                case .increment: delta = 10_000
                case .decrement: delta = -10_000
                @unknown default: delta = 0
                }
                let raw = positionMs + delta
                let target = durationMs > 0 ? max(0, min(durationMs, raw)) : max(0, raw)
                onSeek(target)
            }

            HStack {
                Text(Self.formatTime(elapsed))
                    .foregroundStyle(isScrubbing ? accent : Color.white.opacity(0.80))
                Spacer()
                Text(durationMs > 0 ? "-\(Self.formatTime(remaining))" : "--:--")
                    .foregroundStyle(Color.white.opacity(0.72))
            }
            .waveFont(.clock)
        }
    }

    private static func formatTime(_ ms: Int64) -> String {
        let totalSeconds = max(0, ms / 1000)
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}