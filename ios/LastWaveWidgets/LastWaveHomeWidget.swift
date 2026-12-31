import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct LastWaveHomeWidget: Widget {
    let kind: String = "com.lastwave.ios.homeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LastWaveTimelineProvider()) { entry in
            HomeWidgetView(entry: entry)
        }
        .configurationDisplayName("LastWave Now Playing")
        .description("Artwork-tinted playback controls and live progress on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct HomeWidgetView: View {
    let entry: LastWaveWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var activeTheme: WidgetInterfaceTheme {
        entry.snapshot.interfaceTheme
    }

    private var isUniversalGuest: Bool {
        guard let guest = entry.snapshot.guestBundleName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !guest.isEmpty else {
            return false
        }
        return !guest.localizedCaseInsensitiveContains("lastwave")
    }

    private var spotifyGreen: Color {
        Color(.sRGB, red: 29.0 / 255.0, green: 185.0 / 255.0, blue: 84.0 / 255.0, opacity: 1.0)
    }

    private var spotifyDarkBg: Color {
        Color(.sRGB, red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 18.0 / 255.0, opacity: 1.0)
    }

    private var spotifyElevatedBg: Color {
        Color(.sRGB, red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0, opacity: 1.0)
    }

    private var isIdle: Bool {
        entry.snapshot.trackId == nil
    }

    private var displayTitle: String {
        isIdle ? "Ready to play" : entry.snapshot.title
    }

    private var displaySubtitle: String {
        if !entry.isAppGroupAvailable && isIdle {
            return "App Group unavailable"
        }
        if isIdle {
            return "Open LastWave"
        }
        return entry.snapshot.artist
    }

    private var effectivePalette: WidgetAmbientPalette {
        isIdle ? .fallback : entry.palette
    }

    private var useCustomBackground: Bool {
        renderingMode == .fullColor && showsBackground
    }

    private var qualityLabel: String? {
        LastWaveTimelineProvider.shortQualityLabel(entry.snapshot.qualityBadge)
    }

    private var primaryImage: UIImage? {
        guard let data = entry.artworkData ?? entry.keyframeData else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        Group {
            switch activeTheme {
            case .appleMusic:
                switch family {
                case .systemSmall:
                    smallWidgetView
                case .systemMedium:
                    mediumWidgetView
                case .systemLarge:
                    largeWidgetView
                default:
                    mediumWidgetView
                }
            case .liquidGlass:
                switch family {
                case .systemSmall:
                    liquidGlassSmallView
                case .systemMedium:
                    liquidGlassMediumView
                case .systemLarge:
                    liquidGlassLargeView
                default:
                    liquidGlassMediumView
                }
            case .waves:
                switch family {
                case .systemSmall:
                    wavesSmallWidgetView
                case .systemMedium:
                    wavesMediumWidgetView
                case .systemLarge:
                    wavesLargeWidgetView
                default:
                    wavesMediumWidgetView
                }
            case .spotify:
                switch family {
                case .systemSmall:
                    spotifySmallView
                case .systemMedium:
                    spotifyMediumView
                case .systemLarge:
                    spotifyLargeView
                default:
                    spotifyMediumView
                }
            }
        }
        .containerBackground(for: .widget) {
            widgetBackdrop
        }
        .widgetURL(URL(string: "lastwave://nowplaying"))
    }

    @ViewBuilder
    private var widgetBackdrop: some View {
        if useCustomBackground {
            let p = effectivePalette
            switch activeTheme {
            case .appleMusic:
                ZStack {
                    LinearGradient(
                        stops: [
                            .init(color: p.top.color, location: 0.0),
                            .init(color: p.mid.color, location: 0.52),
                            .init(color: p.bottom.color, location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [p.top.color.opacity(0.45), .clear],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: 220
                    )
                }
            case .liquidGlass:
                ZStack {
                    Color(.sRGB, red: 0.04, green: 0.045, blue: 0.065, opacity: 1.0)
                    RadialGradient(
                        colors: [p.wavesAccentColor.opacity(0.42), p.mid.color.opacity(0.24), .clear],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 230
                    )
                    RadialGradient(
                        colors: [p.top.color.opacity(0.32), .clear],
                        center: .bottomTrailing,
                        startRadius: 10,
                        endRadius: 210
                    )
                }
            case .waves:
                ZStack {
                    p.wavesTonalBackdrop
                    RadialGradient(
                        colors: [p.wavesAccentColor.opacity(0.24), .clear],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 240
                    )
                }
            case .spotify:
                spotifyDarkBg
            }
        } else {
            Color.clear
        }
    }

    private var smallWidgetView: some View {
        let p = effectivePalette
        let darkPlayGlyph = useCustomBackground && primaryImage == nil

        return ZStack {
            if let image = primaryImage, useCustomBackground {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.18), location: 0.0),
                        .init(color: .clear, location: 0.34),
                        .init(color: p.bottom.color.opacity(0.74), location: 0.68),
                        .init(color: p.bottom.color.opacity(0.96), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    if !useCustomBackground, primaryImage != nil {
                        auraArtwork(side: 40, cornerRadius: 9, showAura: false)
                    } else if entry.snapshot.isPlaying {
                        Image(systemName: entry.snapshot.isHapticsEnabled ? "waveform.path.ecg" : "waveform")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .padding(6)
                            .background(Circle().fill(Color.black.opacity(0.32)))
                            .overlay(specularCircleStroke(opacity: 0.24))
                            .widgetAccentable()
                    } else if primaryImage == nil {
                        Image(systemName: "music.note")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.84))
                            .padding(7)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                            .overlay(specularCircleStroke(opacity: 0.24))
                            .widgetAccentable()
                    }

                    Spacer()

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(
                                    useCustomBackground
                                        ? Color.white.opacity(primaryImage != nil ? 0.24 : 0.94)
                                        : Color.white.opacity(0.20)
                                )
                                .frame(width: 34, height: 34)
                                .overlay(specularCircleStroke(opacity: primaryImage != nil || !useCustomBackground ? 0.36 : 0.0))
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(darkPlayGlyph ? p.bottom.color : .white)
                                .contentTransition(.symbolEffect(.replace))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .widgetAccentable()

                    Text(displaySubtitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
                .invalidatableContent()

                if entry.snapshot.durationMs > 0 {
                    WidgetProgressBar(snapshot: entry.snapshot, height: 3)
                        .padding(.top, 8)
                        .invalidatableContent()
                        .widgetAccentable()
                }
            }
            .padding(14)
        }
    }

    private var mediumWidgetView: some View {
        let p = effectivePalette
        return HStack(alignment: .center, spacing: 14) {
            auraArtwork(side: 118, cornerRadius: 14, showAura: useCustomBackground)
                .invalidatableContent()

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    if let label = qualityLabel {
                        Text(label)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.90))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.32), Color.white.opacity(0.08)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 0.6
                                            )
                                    )
                            )
                            .lineLimit(1)
                            .widgetAccentable()
                    } else {
                        Text("LastWave")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.60))
                    }
                    Spacer()
                    if entry.snapshot.isHapticsEnabled {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .widgetAccentable()
                    } else if entry.snapshot.isPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.84))
                            .widgetAccentable()
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(displayTitle)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .widgetAccentable()

                    Text(displaySubtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                }
                .invalidatableContent()

                if entry.snapshot.durationMs > 0 {
                    VStack(spacing: 3) {
                        WidgetProgressBar(snapshot: entry.snapshot, height: 3)
                        WidgetTimestampRow(snapshot: entry.snapshot)
                    }
                    .padding(.top, 7)
                    .invalidatableContent()
                    .widgetAccentable()
                }

                Spacer(minLength: 4)

                HStack(spacing: 14) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.90))
                            .frame(width: 28, height: 30)
                    }
                    .buttonStyle(.plain)

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(useCustomBackground ? Color.white.opacity(0.95) : Color.white.opacity(0.20))
                                .frame(width: 32, height: 32)
                                .overlay(specularCircleStroke(opacity: useCustomBackground ? 0.28 : 0.40))
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(useCustomBackground ? p.bottom.color : .white)
                                .contentTransition(.symbolEffect(.replace))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.90))
                            .frame(width: 28, height: 30)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: ToggleFavoriteIntent()) {
                        Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(entry.snapshot.isFavorite ? Color(red: 1.0, green: 0.32, blue: 0.42) : .white.opacity(0.78))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 28, height: 30)
                            .widgetAccentable()
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxHeight: 118)
        }
        .padding(14)
    }

    private var largeWidgetView: some View {
        let p = effectivePalette
        return GeometryReader { geo in
            let artSide = min(158, max(116, geo.size.height - 216))
            VStack(spacing: 0) {
                HStack {
                    Text("LastWave")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.66))
                    Spacer()
                    if let label = qualityLabel {
                        Text(label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.32), Color.white.opacity(0.08)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 0.6
                                            )
                                    )
                            )
                            .lineLimit(1)
                            .widgetAccentable()
                    }
                }

                Spacer(minLength: 8)

                auraArtwork(side: artSide, cornerRadius: 18, showAura: useCustomBackground)
                    .invalidatableContent()

                Spacer(minLength: 12)

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(displayTitle)
                            .font(.system(size: 18.5, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .widgetAccentable()

                        Text(displaySubtitle)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.74))
                            .lineLimit(1)
                    }
                    .invalidatableContent()

                    Spacer(minLength: 4)

                    Button(intent: ToggleFavoriteIntent()) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 34, height: 34)
                                .overlay(specularCircleStroke(opacity: 0.28))
                            Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(entry.snapshot.isFavorite ? Color(red: 1.0, green: 0.32, blue: 0.42) : .white.opacity(0.86))
                                .contentTransition(.symbolEffect(.replace))
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)
                }

                if entry.snapshot.durationMs > 0 {
                    VStack(spacing: 4) {
                        WidgetProgressBar(snapshot: entry.snapshot, height: 3.5)
                        WidgetTimestampRow(snapshot: entry.snapshot)
                    }
                    .padding(.top, 10)
                    .invalidatableContent()
                    .widgetAccentable()
                }

                HStack(spacing: 0) {
                    Button(intent: ToggleMusicHapticsIntent()) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(entry.snapshot.isHapticsEnabled ? .white : .white.opacity(0.45))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 38, height: 38)
                            .widgetAccentable()
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(useCustomBackground ? Color.white.opacity(0.96) : Color.white.opacity(0.20))
                                .frame(width: 52, height: 52)
                                .overlay(specularCircleStroke(opacity: useCustomBackground ? 0.30 : 0.42))
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(useCustomBackground ? p.bottom.color : .white)
                                .contentTransition(.symbolEffect(.replace))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1.5)
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Color.clear
                        .frame(width: 38, height: 38)
                }
                .padding(.top, 8)
            }
            .padding(16)
        }
    }

    private func auraArtwork(side: CGFloat, cornerRadius: CGFloat, showAura: Bool) -> some View {
        let p = effectivePalette
        return ZStack {
            if showAura {
                RadialGradient(
                    colors: [
                        p.top.color.opacity(0.65),
                        p.mid.color.opacity(0.26),
                        .clear
                    ],
                    center: .center,
                    startRadius: side * 0.12,
                    endRadius: side * 0.88
                )
                .frame(width: side * 1.24, height: side * 1.24)
                .allowsHitTesting(false)
            }

            Group {
                if let image = primaryImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Color.white.opacity(0.10)
                        Image(systemName: "music.note")
                            .font(.system(size: side * 0.34, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.70))
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.40), Color.white.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.6
                    )
            )
            .shadow(color: showAura ? p.top.color.opacity(0.34) : .clear, radius: 14, x: 0, y: 6)
            .widgetAccentable()
        }
        .frame(width: side, height: side)
    }

    private func specularCircleStroke(opacity: Double) -> some View {
        Circle()
            .strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(opacity), Color.white.opacity(opacity * 0.25)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.6
            )
    }

    private func frostedGlassSurface(cornerRadius: CGFloat, accent: Color) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(useCustomBackground ? 0.19 : 0.12),
                        accent.opacity(useCustomBackground ? 0.16 : 0.08),
                        Color.white.opacity(0.06)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.48),
                                Color.white.opacity(0.10),
                                accent.opacity(0.32)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            )
    }

    private func frostedCircleButtonBackground(accent: Color, isProminent: Bool = false) -> some View {
        Circle()
            .fill(
                LinearGradient(
                    colors: isProminent
                        ? [Color.white.opacity(useCustomBackground ? 0.96 : 0.30), accent.opacity(useCustomBackground ? 0.28 : 0.16)]
                        : [Color.white.opacity(0.24), Color.white.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(isProminent ? 0.72 : 0.48), Color.white.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            )
    }

    private var liquidGlassSmallView: some View {
        let p = effectivePalette
        let glow = p.wavesAccentColor
        let isCompactType = !dynamicTypeSize.isAccessibilitySize

        return VStack(spacing: 8) {
            HStack(alignment: .center) {
                auraArtwork(side: isCompactType ? 48 : 40, cornerRadius: 12, showAura: useCustomBackground)
                    .invalidatableContent()

                Spacer(minLength: 4)

                Button(intent: PlayPauseIntent()) {
                    ZStack {
                        frostedCircleButtonBackground(accent: glow, isProminent: true)
                            .frame(width: 44, height: 44)
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(useCustomBackground ? Color.black : .white)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(x: entry.snapshot.isPlaying ? 0 : 1.5)
                            .widgetAccentable()
                    }
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(displayTitle)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .widgetAccentable()

                Text(displaySubtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                if entry.snapshot.durationMs > 0 {
                    WidgetProgressBar(snapshot: entry.snapshot, height: 3.5, tintColor: glow)
                        .padding(.top, 4)
                        .widgetAccentable()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(frostedGlassSurface(cornerRadius: 16, accent: glow))
            .invalidatableContent()
        }
        .padding(12)
    }

    private var liquidGlassMediumView: some View {
        let p = effectivePalette
        let glow = p.wavesAccentColor

        return HStack(spacing: 12) {
            auraArtwork(side: 106, cornerRadius: 18, showAura: useCustomBackground)
                .invalidatableContent()

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if let label = qualityLabel {
                        Text(label)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule(style: .continuous).fill(Color.white.opacity(0.16)))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 0.7))
                            .lineLimit(1)
                            .widgetAccentable()
                    } else {
                        Text("Liquid Glass")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.74))
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: entry.snapshot.isPlaying ? "waveform" : "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(glow)
                        .widgetAccentable()
                }

                Text(displayTitle)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .widgetAccentable()

                Text(displaySubtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if entry.snapshot.durationMs > 0 {
                    VStack(spacing: 2) {
                        WidgetProgressBar(snapshot: entry.snapshot, height: 3.5, tintColor: glow)
                        WidgetTimestampRow(snapshot: entry.snapshot)
                    }
                    .widgetAccentable()
                }

                HStack(spacing: 10) {
                    Button(intent: PreviousTrackIntent()) {
                        ZStack {
                            frostedCircleButtonBackground(accent: glow)
                                .frame(width: 30, height: 30)
                            Image(systemName: "backward.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            frostedCircleButtonBackground(accent: glow, isProminent: true)
                                .frame(width: 36, height: 36)
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 14, weight: .heavy))
                                .foregroundStyle(useCustomBackground ? Color.black : .white)
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)

                    Button(intent: NextTrackIntent()) {
                        ZStack {
                            frostedCircleButtonBackground(accent: glow)
                                .frame(width: 30, height: 30)
                            Image(systemName: "forward.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 2)

                    Button(intent: ToggleFavoriteIntent()) {
                        ZStack {
                            frostedCircleButtonBackground(accent: glow)
                                .frame(width: 30, height: 30)
                            Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(entry.snapshot.isFavorite ? glow : .white.opacity(0.84))
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(11)
            .background(frostedGlassSurface(cornerRadius: 18, accent: glow))
            .invalidatableContent()
        }
        .padding(12)
    }

    private var liquidGlassLargeView: some View {
        let p = effectivePalette
        let glow = p.wavesAccentColor

        return GeometryReader { geo in
            let isCompactType = !dynamicTypeSize.isAccessibilitySize
            let artSide = min(146, max(96, geo.size.height - 232))

            VStack(spacing: 10) {
                HStack {
                    Text("Liquid Glass")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(frostedGlassSurface(cornerRadius: 12, accent: glow))
                    Spacer()
                    if let label = qualityLabel {
                        Text(label)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(frostedGlassSurface(cornerRadius: 12, accent: glow))
                            .widgetAccentable()
                    }
                }

                auraArtwork(side: isCompactType ? artSide : max(86, artSide - 22), cornerRadius: 20, showAura: useCustomBackground)
                    .invalidatableContent()

                VStack(spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayTitle)
                                .font(.system(size: isCompactType ? 17 : 15, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                                .widgetAccentable()
                            Text(displaySubtitle)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                        }
                        Spacer(minLength: 4)
                        Button(intent: ToggleFavoriteIntent()) {
                            ZStack {
                                frostedCircleButtonBackground(accent: glow)
                                    .frame(width: 36, height: 36)
                                Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(entry.snapshot.isFavorite ? glow : .white.opacity(0.86))
                                    .widgetAccentable()
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if entry.snapshot.durationMs > 0 {
                        VStack(spacing: 4) {
                            WidgetProgressBar(snapshot: entry.snapshot, height: 4, tintColor: glow)
                            WidgetTimestampRow(snapshot: entry.snapshot)
                        }
                        .widgetAccentable()
                    }

                    HStack(spacing: 14) {
                        Button(intent: ToggleMusicHapticsIntent()) {
                            ZStack {
                                frostedCircleButtonBackground(accent: glow)
                                    .frame(width: 38, height: 38)
                                Image(systemName: "waveform.path.ecg")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(entry.snapshot.isHapticsEnabled ? glow : .white.opacity(0.60))
                                    .widgetAccentable()
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 2)

                        Button(intent: PreviousTrackIntent()) {
                            ZStack {
                                frostedCircleButtonBackground(accent: glow)
                                    .frame(width: 42, height: 42)
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)

                        Button(intent: PlayPauseIntent()) {
                            ZStack {
                                frostedCircleButtonBackground(accent: glow, isProminent: true)
                                    .frame(width: 54, height: 54)
                                Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 20, weight: .heavy))
                                    .foregroundStyle(useCustomBackground ? Color.black : .white)
                                    .offset(x: entry.snapshot.isPlaying ? 0 : 1.5)
                                    .widgetAccentable()
                            }
                        }
                        .buttonStyle(.plain)

                        Button(intent: NextTrackIntent()) {
                            ZStack {
                                frostedCircleButtonBackground(accent: glow)
                                    .frame(width: 42, height: 42)
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 2)

                        Color.clear.frame(width: 38, height: 38)
                    }
                }
                .padding(14)
                .background(frostedGlassSurface(cornerRadius: 22, accent: glow))
                .invalidatableContent()
            }
            .padding(14)
        }
    }

    private var spotifySmallView: some View {
        let green = spotifyGreen
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                squareSpotifyArtwork(side: 52, cornerRadius: 6)

                Spacer(minLength: 4)

                Button(intent: PlayPauseIntent()) {
                    ZStack {
                        Circle()
                            .fill(useCustomBackground ? green : Color.white.opacity(0.24))
                            .frame(width: 36, height: 36)
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(useCustomBackground ? Color.black : .white)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                            .widgetAccentable()
                    }
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .widgetAccentable()

                Text(displaySubtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .invalidatableContent()

            if entry.snapshot.durationMs > 0 {
                WidgetProgressBar(snapshot: entry.snapshot, height: 3, tintColor: green)
                    .padding(.top, 8)
                    .invalidatableContent()
                    .widgetAccentable()
            }
        }
        .padding(14)
    }

    private var spotifyMediumView: some View {
        let green = spotifyGreen
        return HStack(alignment: .center, spacing: 14) {
            squareSpotifyArtwork(side: 108, cornerRadius: 8)
                .invalidatableContent()

            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .widgetAccentable()

                    Text(displaySubtitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .invalidatableContent()

                Spacer(minLength: 4)

                if entry.snapshot.durationMs > 0 {
                    VStack(spacing: 3) {
                        WidgetProgressBar(snapshot: entry.snapshot, height: 3, tintColor: green)
                        WidgetTimestampRow(snapshot: entry.snapshot)
                    }
                    .invalidatableContent()
                    .widgetAccentable()
                }

                Spacer(minLength: 4)

                HStack(spacing: 14) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 30, height: 32)
                    }
                    .buttonStyle(.plain)

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(useCustomBackground ? green : Color.white.opacity(0.24))
                                .frame(width: 36, height: 36)
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(useCustomBackground ? Color.black : .white)
                                .contentTransition(.symbolEffect(.replace))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 30, height: 32)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    if !isUniversalGuest {
                        Button(intent: ToggleFavoriteIntent()) {
                            Image(systemName: entry.snapshot.isFavorite ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(entry.snapshot.isFavorite ? green : Color.white.opacity(0.74))
                                .frame(width: 30, height: 32)
                                .widgetAccentable()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 112)
        }
        .padding(14)
    }

    private var spotifyLargeView: some View {
        let green = spotifyGreen
        return GeometryReader { geo in
            let isCompactType = !dynamicTypeSize.isAccessibilitySize
            let artSide = min(168, max(110, geo.size.height - 208))

            VStack(spacing: 0) {
                HStack {
                    Text(displaySubtitle)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.66))
                        .lineLimit(1)
                    Spacer()
                    if let label = qualityLabel {
                        Text(label)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(useCustomBackground ? green : .white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule(style: .continuous).fill(spotifyElevatedBg))
                            .lineLimit(1)
                            .widgetAccentable()
                    }
                }

                Spacer(minLength: 8)

                squareSpotifyArtwork(side: isCompactType ? artSide : max(96, artSide - 24), cornerRadius: 10)
                    .invalidatableContent()

                Spacer(minLength: 12)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayTitle)
                            .font(.system(size: isCompactType ? 18 : 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .widgetAccentable()
                        Text(displaySubtitle)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.68))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    if !isUniversalGuest {
                        Button(intent: ToggleFavoriteIntent()) {
                            Image(systemName: entry.snapshot.isFavorite ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(entry.snapshot.isFavorite ? green : Color.white.opacity(0.78))
                                .frame(width: 34, height: 34)
                                .widgetAccentable()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .invalidatableContent()

                if entry.snapshot.durationMs > 0 {
                    VStack(spacing: 4) {
                        WidgetProgressBar(snapshot: entry.snapshot, height: 3.5, tintColor: green)
                        WidgetTimestampRow(snapshot: entry.snapshot)
                    }
                    .padding(.top, 10)
                    .invalidatableContent()
                    .widgetAccentable()
                }

                HStack(spacing: 0) {
                    if !isUniversalGuest {
                        Button(intent: ToggleMusicHapticsIntent()) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(entry.snapshot.isHapticsEnabled ? green : Color.white.opacity(0.45))
                                .frame(width: 38, height: 38)
                                .widgetAccentable()
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(width: 38, height: 38)
                    }

                    Spacer()

                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(useCustomBackground ? green : Color.white.opacity(0.24))
                                .frame(width: 52, height: 52)
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 21, weight: .bold))
                                .foregroundStyle(useCustomBackground ? Color.black : .white)
                                .contentTransition(.symbolEffect(.replace))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1.5)
                                .widgetAccentable()
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Color.clear.frame(width: 38, height: 38)
                }
                .padding(.top, 10)
            }
            .padding(16)
        }
    }

    private func squareSpotifyArtwork(side: CGFloat, cornerRadius: CGFloat) -> some View {
        Group {
            if let image = primaryImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    spotifyElevatedBg
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.34, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.66))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .widgetAccentable()
    }

    private var wavesSmallWidgetView: some View {
        let p = effectivePalette
        let accent = p.wavesAccentColor
        let onAccent = p.wavesOnAccentColor
        let progress = entry.snapshot.normalizedProgress(at: entry.date)
        let isCompactType = !dynamicTypeSize.isAccessibilitySize
        let ringSize: CGFloat = isCompactType ? 82 : 68

        return VStack(spacing: isCompactType ? 8 : 5) {
            ZStack {
                if let image = primaryImage, useCustomBackground {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: ringSize - 10, height: ringSize - 10)
                        .clipShape(Circle())
                        .overlay(Circle().fill(Color.black.opacity(0.32)))
                } else {
                    Circle()
                        .fill(useCustomBackground ? p.wavesTonalSurface : Color.white.opacity(0.12))
                        .frame(width: ringSize - 10, height: ringSize - 10)
                }

                Circle()
                    .stroke(Color.white.opacity(0.16), lineWidth: 5)
                    .frame(width: ringSize, height: ringSize)

                if entry.snapshot.durationMs > 0 {
                    Circle()
                        .trim(from: 0, to: max(0.03, progress))
                        .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .frame(width: ringSize, height: ringSize)
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }

                Button(intent: PlayPauseIntent()) {
                    ZStack {
                        Circle()
                            .fill(useCustomBackground ? accent : Color.white.opacity(0.24))
                            .frame(width: ringSize * 0.56, height: ringSize * 0.56)
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: isCompactType ? 20 : 16, weight: .heavy))
                            .foregroundStyle(useCustomBackground ? onAccent : .white)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(x: entry.snapshot.isPlaying ? 0 : 1.5)
                            .widgetAccentable()
                    }
                }
                .buttonStyle(.plain)

                if entry.snapshot.isShuffleEnabled == true {
                    Image(systemName: "shuffle")
                        .font(.system(size: 8.5, weight: .black))
                        .foregroundStyle(onAccent)
                        .padding(4)
                        .background(Circle().fill(accent))
                        .offset(x: ringSize * 0.36, y: -ringSize * 0.36)
                        .widgetAccentable()
                }
            }
            .invalidatableContent()

            VStack(spacing: 1) {
                Text(displayTitle)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .widgetAccentable()
                Text(displaySubtitle)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .invalidatableContent()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
    }

    private var wavesMediumWidgetView: some View {
        let p = effectivePalette
        let accent = p.wavesAccentColor
        let onAccent = p.wavesOnAccentColor
        let progress = entry.snapshot.normalizedProgress(at: entry.date)
        let isCompactType = !dynamicTypeSize.isAccessibilitySize
        let artRingSize: CGFloat = isCompactType ? 62 : 50

        return VStack(spacing: 6) {
            HStack(spacing: 12) {
                ZStack {
                    Group {
                        if let image = primaryImage {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            ZStack {
                                Color.white.opacity(0.10)
                                Image(systemName: "music.note")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                    }
                    .frame(width: artRingSize - 8, height: artRingSize - 8)
                    .clipShape(Circle())

                    Circle()
                        .stroke(Color.white.opacity(0.16), lineWidth: 3.5)
                        .frame(width: artRingSize, height: artRingSize)

                    if entry.snapshot.durationMs > 0 {
                        Circle()
                            .trim(from: 0, to: max(0.03, progress))
                            .stroke(accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            .frame(width: artRingSize, height: artRingSize)
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                    }
                }
                .invalidatableContent()

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(Date(), style: .time)
                            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)

                        if entry.snapshot.isShuffleEnabled == true {
                            HStack(spacing: 3) {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("Shuffle")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(onAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule(style: .continuous).fill(accent))
                            .widgetAccentable()
                        }

                        if let label = qualityLabel {
                            Text(label)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.86))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 2)

                        Button(intent: ToggleFavoriteIntent()) {
                            Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(entry.snapshot.isFavorite ? accent : .white.opacity(0.74))
                                .contentTransition(.symbolEffect(.replace))
                                .widgetAccentable()
                        }
                        .buttonStyle(.plain)
                    }

                    Text(displayTitle)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .widgetAccentable()

                    Text(displaySubtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .invalidatableContent()
            }

            if entry.snapshot.durationMs > 0 {
                WidgetProgressBar(snapshot: entry.snapshot, height: 3.5, tintColor: accent)
                    .widgetAccentable()
            }

            HStack(spacing: 12) {
                Button(intent: PreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)

                Button(intent: PlayPauseIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .heavy))
                            .contentTransition(.symbolEffect(.replace))
                        Text(entry.snapshot.isPlaying ? "Pause" : "Play")
                            .font(.system(size: 12.5, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(useCustomBackground ? onAccent : .white)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(
                        Capsule(style: .continuous)
                            .fill(useCustomBackground ? accent : Color.white.opacity(0.24))
                    )
                    .widgetAccentable()
                }
                .buttonStyle(.plain)

                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(useCustomBackground ? p.wavesTonalSurface : Color.clear)
                .padding(5)
        )
    }

    private var wavesLargeWidgetView: some View {
        let p = effectivePalette
        let accent = p.wavesAccentColor
        let onAccent = p.wavesOnAccentColor
        let progress = entry.snapshot.normalizedProgress(at: entry.date)
        let isCompactType = !dynamicTypeSize.isAccessibilitySize
        let artRingSize: CGFloat = isCompactType ? 66 : 52
        let activeLyric = entry.snapshot.activeLyricLine?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextLyric = entry.snapshot.activeLyricNextLine?.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: isCompactType ? 12 : 8) {
            HStack(spacing: 8) {
                Text(Date(), style: .time)
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.80))

                if entry.snapshot.isShuffleEnabled == true {
                    HStack(spacing: 3) {
                        Image(systemName: "shuffle")
                            .font(.system(size: 9, weight: .bold))
                        Text("Shuffle")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule(style: .continuous).fill(accent))
                    .widgetAccentable()
                }

                Spacer(minLength: 4)

                if let label = qualityLabel {
                    Text(label)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                        .lineLimit(1)
                }

                Button(intent: ToggleFavoriteIntent()) {
                    Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(entry.snapshot.isFavorite ? accent : .white.opacity(0.80))
                        .frame(width: 30, height: 30)
                        .widgetAccentable()
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                ZStack {
                    Group {
                        if let image = primaryImage {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            ZStack {
                                Color.white.opacity(0.10)
                                Image(systemName: "music.note")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                    }
                    .frame(width: artRingSize - 8, height: artRingSize - 8)
                    .clipShape(Circle())

                    Circle()
                        .stroke(Color.white.opacity(0.16), lineWidth: 3.5)
                        .frame(width: artRingSize, height: artRingSize)

                    if entry.snapshot.durationMs > 0 {
                        Circle()
                            .trim(from: 0, to: max(0.03, progress))
                            .stroke(accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            .frame(width: artRingSize, height: artRingSize)
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                    }
                }
                .invalidatableContent()

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .font(.system(size: isCompactType ? 17 : 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.76)
                        .widgetAccentable()

                    Text(displaySubtitle)
                        .font(.system(size: isCompactType ? 13 : 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .invalidatableContent()

                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 6) {
                if let activeLyric, !activeLyric.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Capsule(style: .continuous)
                            .fill(accent)
                            .frame(width: 3.5)
                            .padding(.vertical, 2)
                            .widgetAccentable()

                        VStack(alignment: .leading, spacing: 6) {
                            Text(activeLyric)
                                .font(.system(size: isCompactType ? 18.5 : 15.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .lineLimit(3)
                                .minimumScaleFactor(0.72)
                                .widgetAccentable()

                            if let nextLyric, !nextLyric.isEmpty {
                                Text(nextLyric)
                                    .font(.system(size: isCompactType ? 14 : 12.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.48))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.74)
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isIdle ? "LastWave Karaoke" : "Now Playing")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(accent)
                        Text(isIdle ? "Play any song to show live synced lyrics here." : "\(displayTitle) · \(displaySubtitle)")
                            .font(.system(size: isCompactType ? 15 : 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(2)
                            .minimumScaleFactor(0.76)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(useCustomBackground ? p.wavesTonalSurface : Color.white.opacity(0.10))
            )
            .invalidatableContent()

            if entry.snapshot.durationMs > 0 {
                VStack(spacing: 4) {
                    WidgetProgressBar(snapshot: entry.snapshot, height: 4, tintColor: accent)
                    WidgetTimestampRow(snapshot: entry.snapshot)
                }
                .invalidatableContent()
                .widgetAccentable()
            }

            HStack(spacing: 10) {
                Button(intent: ToggleMusicHapticsIntent()) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(entry.snapshot.isHapticsEnabled ? accent : .white.opacity(0.55))
                        .frame(width: 42, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                        .widgetAccentable()
                }
                .buttonStyle(.plain)

                Button(intent: PreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)

                Button(intent: PlayPauseIntent()) {
                    HStack(spacing: 6) {
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .heavy))
                            .contentTransition(.symbolEffect(.replace))
                        Text(entry.snapshot.isPlaying ? "Pause" : "Play")
                            .font(.system(size: 13.5, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(useCustomBackground ? onAccent : .white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        Capsule(style: .continuous)
                            .fill(useCustomBackground ? accent : Color.white.opacity(0.24))
                    )
                    .widgetAccentable()
                }
                .buttonStyle(.plain)

                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
    }
}

private struct WidgetProgressBar: View {
    let snapshot: WidgetSnapshot
    let height: CGFloat
    var tintColor: Color = .white

    var body: some View {
        let clampedPos = min(max(0, snapshot.positionMs), snapshot.durationMs)
        let safeTotal = Double(max(1, snapshot.durationMs))
        Group {
            if snapshot.isPlaying {
                let start = snapshot.updatedAt.addingTimeInterval(-Double(clampedPos) / 1000.0)
                let end = start.addingTimeInterval(Double(snapshot.durationMs) / 1000.0)
                if end > start {
                    ProgressView(timerInterval: start...end, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.linear)
                    .tint(tintColor)
                } else {
                    ProgressView(value: Double(clampedPos), total: safeTotal)
                        .progressViewStyle(.linear)
                        .tint(tintColor)
                }
            } else {
                ProgressView(value: Double(clampedPos), total: safeTotal)
                    .progressViewStyle(.linear)
                    .tint(tintColor)
            }
        }
        .labelsHidden()
        .frame(height: height)
        .clipShape(Capsule(style: .continuous))
        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.22)))
    }
}

private struct WidgetTimestampRow: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        let clampedPos = min(max(0, snapshot.positionMs), snapshot.durationMs)
        let start = snapshot.updatedAt.addingTimeInterval(-Double(clampedPos) / 1000.0)
        let end = start.addingTimeInterval(Double(snapshot.durationMs) / 1000.0)
        let needsHours = snapshot.durationMs >= 3_600_000

        HStack(spacing: 4) {
            if snapshot.isPlaying && end > start {
                Text(needsHours ? "00:00:00" : "00:00")
                    .hidden()
                    .overlay(alignment: .leading) {
                        Text(timerInterval: start...end, countsDown: false)
                            .fixedSize(horizontal: true, vertical: false)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                Spacer(minLength: 4)
                Text(needsHours ? "-00:00:00" : "-00:00")
                    .hidden()
                    .overlay(alignment: .trailing) {
                        HStack(spacing: 0) {
                            Text("-")
                            Text(timerInterval: start...end, countsDown: true)
                                .fixedSize(horizontal: true, vertical: false)
                                .lineLimit(1)
                                .contentTransition(.numericText())
                        }
                    }
            } else {
                Text(formatWidgetTimestamp(clampedPos))
                Spacer(minLength: 4)
                Text("-\(formatWidgetTimestamp(max(0, snapshot.durationMs - clampedPos)))")
            }
        }
        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
        .foregroundStyle(.white.opacity(0.72))
    }
}

private func formatWidgetTimestamp(_ ms: Int64) -> String {
    let totalSeconds = max(0, Int(ms / 1000))
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let seconds = totalSeconds % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%d:%02d", minutes, seconds)
}