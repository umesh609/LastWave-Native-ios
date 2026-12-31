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
}

private struct WidgetProgressBar: View {
    let snapshot: WidgetSnapshot
    let height: CGFloat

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
                    .tint(.white)
                } else {
                    ProgressView(value: Double(clampedPos), total: safeTotal)
                        .progressViewStyle(.linear)
                        .tint(.white)
                }
            } else {
                ProgressView(value: Double(clampedPos), total: safeTotal)
                    .progressViewStyle(.linear)
                    .tint(.white)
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