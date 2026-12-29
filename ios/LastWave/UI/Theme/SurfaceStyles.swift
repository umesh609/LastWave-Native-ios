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

// MARK: - Real Native iOS 26 Liquid Glass

/// Native Liquid Glass optical variant: `.regular` for content/chrome, `.clear` over live video Canvas.
enum GlassStyleVariant: Sendable {
    case regular
    case clear
}

/// Groups adjacent Liquid Glass elements inside a single iOS 26 `GlassEffectContainer`
/// with optional droplet-merge spacing; passes through unchanged prior to iOS 26.
struct RealGlassContainer<Content: View>: View {
    var spacing: CGFloat? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(iOS 26, *) {
            if let spacing {
                GlassEffectContainer(spacing: spacing) {
                    content()
                }
            } else {
                GlassEffectContainer {
                    content()
                }
            }
        } else {
            content()
        }
    }
}

/// Applies genuine Apple iOS 26 Liquid Glass (`glassEffect(_:in:)`) on iOS 26+,
/// falling back cleanly to a calm grouped surface on iOS 18–25 or when Reduce Transparency is active.
struct RealLiquidGlassModifier<GlassShape: InsettableShape>: ViewModifier {
    let shape: GlassShape
    var variant: GlassStyleVariant = .regular
    var enabled: Bool = true
    var tint: Color? = nil
    var tintOpacity: Double = 0.18
    var interactive: Bool = true
    var fallbackColor: Color? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let fallback = reduceTransparency
            ? theme.surface
            : (fallbackColor ?? (variant == .clear ? Color.black.opacity(isDark ? 0.36 : 0.14) : theme.surface))

        if #available(iOS 26, *), enabled, !reduceTransparency {
            if variant == .clear {
                if let tint {
                    content.glassEffect(
                        interactive
                            ? .clear.tint(tint.opacity(tintOpacity)).interactive()
                            : .clear.tint(tint.opacity(tintOpacity)),
                        in: shape
                    )
                } else {
                    content.glassEffect(
                        interactive ? .clear.interactive() : .clear,
                        in: shape
                    )
                }
            } else if let tint {
                content.glassEffect(
                    interactive
                        ? .regular.tint(tint.opacity(tintOpacity)).interactive()
                        : .regular.tint(tint.opacity(tintOpacity)),
                    in: shape
                )
            } else {
                content.glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: shape
                )
            }
        } else {
            content
                .background {
                    shape.fill(fallback)
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(isDark ? 0.10 : 0.06))
                            }
                        }
                }
                .overlay(
                    shape.strokeBorder(theme.isPureBlack ? Color.white.opacity(0.18) : theme.hairlineBorder, lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(isDark ? 0.30 : 0.08), radius: 14, x: 0, y: 6)
        }
    }
}

/// Preserved modifier entry point used by floating bars, backed directly by real iOS 26 Liquid Glass.
struct LiquidGlassBarModifier: ViewModifier {
    var cornerRadius: CGFloat = LastWaveRadius.card
    var variant: GlassStyleVariant = .regular
    var enabled: Bool = true
    var tint: Color? = nil
    var tintOpacity: Double = 0.16
    var elevation: Double = 1.0
    var glowOpacity: Double = 0.0

    func body(content: Content) -> some View {
        content.modifier(
            RealLiquidGlassModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                variant: variant,
                enabled: enabled,
                tint: tint,
                tintOpacity: tintOpacity,
                interactive: true
            )
        )
    }
}

extension View {
    func liquidGlassBar(
        cornerRadius: CGFloat = LastWaveRadius.card,
        variant: GlassStyleVariant = .regular,
        enabled: Bool = true,
        tint: Color? = nil,
        tintOpacity: Double = 0.16,
        elevation: Double = 1.0,
        glowOpacity: Double = 0.0
    ) -> some View {
        modifier(
            LiquidGlassBarModifier(
                cornerRadius: cornerRadius,
                variant: variant,
                enabled: enabled,
                tint: tint,
                tintOpacity: tintOpacity,
                elevation: elevation,
                glowOpacity: glowOpacity
            )
        )
    }

    func realLiquidGlass<S: InsettableShape>(
        in shape: S,
        variant: GlassStyleVariant = .regular,
        tint: Color? = nil,
        tintOpacity: Double = 0.18,
        interactive: Bool = true,
        fallbackColor: Color? = nil
    ) -> some View {
        modifier(
            RealLiquidGlassModifier(
                shape: shape,
                variant: variant,
                enabled: true,
                tint: tint,
                tintOpacity: tintOpacity,
                interactive: interactive,
                fallbackColor: fallbackColor
            )
        )
    }

    @ViewBuilder
    func realGlassEffectID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func realGlassEffectUnion<ID: Hashable & Sendable>(id: ID, namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) {
            self.glassEffectUnion(id: id, namespace: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func realGlassTransitionMatched() -> some View {
        if #available(iOS 26, *) {
            self.glassEffectTransition(.matchedGeometry)
        } else {
            self
        }
    }

    @ViewBuilder
    func realGlassTransitionMaterialize() -> some View {
        if #available(iOS 26, *) {
            self.glassEffectTransition(.materialize)
        } else {
            self
        }
    }

    @ViewBuilder
    func softScrollEdge(_ edges: Edge.Set = .vertical) -> some View {
        if #available(iOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
    }

    func zoomTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        self.matchedTransitionSource(id: id, in: namespace)
    }

    func zoomSheetPresentation<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID) -> some View {
        self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
    }

    func pressScaleFeedback(scale: CGFloat = 0.95) -> some View {
        buttonStyle(PressScaleButtonStyle(pressedScale: scale))
    }
}

struct PressScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        PressScaleButtonBody(configuration: configuration, pressedScale: pressedScale)
    }

    private struct PressScaleButtonBody: View {
        let configuration: Configuration
        let pressedScale: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? (reduceMotion ? 0.99 : pressedScale) : 1.0)
                .opacity(configuration.isPressed ? 0.88 : 1.0)
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: configuration.isPressed)
        }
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

// MARK: - Interactive Draggable Glass Segmented Control

private struct SegmentFramePreferenceKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Kavsoft-style interactive pill segmented control with a draggable Liquid Glass lens.
struct GlassSegmentedControl<Selection: Hashable & Sendable>: View {
    let options: [Selection]
    @Binding var selection: Selection
    var tint: Color? = nil
    let title: (Selection) -> String
    var symbol: ((Selection) -> String)? = nil

    @Environment(ThemeController.self) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Namespace private var segmentNS
    @State private var itemFrames: [Int: CGRect] = [:]
    @State private var isDragging = false
    @State private var dragCenterX: CGFloat? = nil

    private var selectedIndex: Int {
        options.firstIndex(of: selection) ?? 0
    }

    var body: some View {
        let activeTint = tint ?? theme.accent
        let lensFallback = reduceTransparency
            ? activeTint
            : activeTint.opacity(colorScheme == .light ? 0.16 : 0.24)
        let lensTextColor: Color = reduceTransparency
            ? activeTint.contrastingForeground
            : theme.accentOnSurface

        RealGlassContainer(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(Array(options.enumerated()), id: \.offset) { index, item in
                    let isSelected = item == selection
                    Button {
                        guard selection != item else { return }
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            selection = item
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if let symbol {
                                Image(systemName: symbol(item))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(title(item))
                                .font(.caption.weight(isSelected ? .bold : .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(isSelected ? lensTextColor : theme.secondaryText)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: SegmentFramePreferenceKey.self,
                                value: [index: geo.frame(in: .named("GlassSegmentSpace"))]
                            )
                        }
                    )
                    .accessibilityLabel(title(item))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(alignment: .leading) {
                GeometryReader { trackGeo in
                    if let frame = itemFrames[selectedIndex] {
                        let lensWidth = max(frame.width, 44)
                        let halfW = lensWidth / 2
                        let targetCenterX = dragCenterX ?? frame.midX
                        let clampedCenter = min(max(targetCenterX, halfW + 4), max(trackGeo.size.width - halfW - 4, halfW + 4))
                        let offsetX = clampedCenter - halfW

                        Capsule(style: .continuous)
                            .fill(Color.clear)
                            .frame(width: lensWidth, height: max(frame.height, 36))
                            .realLiquidGlass(
                                in: Capsule(style: .continuous),
                                tint: activeTint,
                                tintOpacity: 0.24,
                                interactive: true,
                                fallbackColor: lensFallback
                            )
                            .realGlassEffectID("activeSegmentLens", in: segmentNS)
                            .scaleEffect(
                                x: (isDragging && !reduceMotion) ? 1.04 : 1.0,
                                y: (isDragging && !reduceMotion) ? 1.08 : 1.0
                            )
                            .offset(x: offsetX, y: (trackGeo.size.height - max(frame.height, 36)) / 2)
                            .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: selectedIndex)
                            .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: isDragging)
                    }
                }
            }
            .background {
                Capsule(style: .continuous)
                    .fill(theme.subtleFill)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(theme.hairlineBorder, lineWidth: 0.65)
                    )
            }
            .coordinateSpace(.named("GlassSegmentSpace"))
            .onPreferenceChange(SegmentFramePreferenceKey.self) { frames in
                Task { @MainActor in
                    itemFrames = frames
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named("GlassSegmentSpace"))
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                        }
                        dragCenterX = value.location.x
                        if let hit = itemFrames.first(where: { value.location.x >= $0.value.minX && value.location.x <= $0.value.maxX })?.key,
                           options.indices.contains(hit),
                           options[hit] != selection {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                                selection = options[hit]
                            }
                        }
                    }
                    .onEnded { value in
                        if let hit = itemFrames.min(by: { abs($0.value.midX - value.location.x) < abs($1.value.midX - value.location.x) })?.key,
                           options.indices.contains(hit) {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                                selection = options[hit]
                            }
                        }
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            dragCenterX = nil
                            isDragging = false
                        }
                    }
            )
            .sensoryFeedback(.selection, trigger: selection)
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
