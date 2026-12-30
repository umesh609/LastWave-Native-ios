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

    private var subtitleText: String {
        if !entry.isAppGroupAvailable && entry.snapshot.trackId == nil {
            return "App Group unavailable"
        }
        return entry.snapshot.artist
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

    private var widgetBackdrop: some View {
        let p = entry.palette
        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: p.top.color, location: 0.0),
                    .init(color: p.mid.color, location: 0.52),
                    .init(color: p.bottom.color, location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if renderingMode == .fullColor {
                RadialGradient(
                    colors: [p.top.color.opacity(0.45), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 220
                )
            }
        }
    }

    private var smallWidgetView: some View {
        ZStack {
            if let image = primaryImage, renderingMode == .fullColor {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.18), location: 0.0),
                        .init(color: .clear, location: 0.34),
                        .init(color: entry.palette.bottom.color.opacity(0.72), location: 0.68),
                        .init(color: entry.palette.bottom.color.opacity(0.96), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    if entry.snapshot.isPlaying {
                        Image(systemName: entry.snapshot.isHapticsEnabled ? "waveform.path.ecg" : "waveform")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(6)
                            .background(Circle().fill(Color.black.opacity(0.32)))
                    } else if primaryImage == nil {
                        Image(systemName: "music.note")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(7)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                    }

                    Spacer()

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(primaryImage != nil ? 0.24 : 0.94))
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(primaryImage != nil ? 0.28 : 0.0), lineWidth: 0.7)
                                )
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(primaryImage != nil ? .white : entry.palette.bottom.color)
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.snapshot.title)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }

                if entry.snapshot.durationMs > 0 {
                    WidgetProgressBar(snapshot: entry.snapshot, height: 3)
                        .padding(.top, 8)
                }
            }
            .padding(14)
        }
    }

    private var mediumWidgetView: some View {
        HStack(alignment: .center, spacing: 14) {
            squareArtwork(side: 118, cornerRadius: 14)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    if let label = qualityLabel {
                        Text(label)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.14))
                            )
                            .lineLimit(1)
                    } else {
                        Text("LastWave")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer()
                    if entry.snapshot.isHapticsEnabled {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    } else if entry.snapshot.isPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }

                Spacer(minLength: 6)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.snapshot.title)
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }

                if entry.snapshot.durationMs > 0 {
                    WidgetProgressBar(snapshot: entry.snapshot, height: 3)
                        .padding(.top, 9)
                }

                Spacer(minLength: 8)

                HStack(spacing: 14) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 28, height: 30)
                    }
                    .buttonStyle(.plain)

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.95))
                                .frame(width: 34, height: 34)
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(entry.palette.bottom.color)
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                        }
                    }
                    .buttonStyle(.plain)

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 28, height: 30)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: ToggleFavoriteIntent()) {
                        Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(entry.snapshot.isFavorite ? Color(red: 1.0, green: 0.32, blue: 0.42) : .white.opacity(0.75))
                            .frame(width: 28, height: 30)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxHeight: 118)
        }
        .padding(14)
    }

    private var largeWidgetView: some View {
        GeometryReader { geo in
            let artSide = min(168, max(122, geo.size.height - 200))
            VStack(spacing: 0) {
            HStack {
                Text("LastWave")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                if let label = qualityLabel {
                    Text(label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.14))
                        )
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 10)

            squareArtwork(side: artSide, cornerRadius: 18)
                .shadow(color: .black.opacity(0.42), radius: 14, x: 0, y: 8)

            Spacer(minLength: 14)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(entry.snapshot.title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(intent: ToggleFavoriteIntent()) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 34, height: 34)
                        Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(entry.snapshot.isFavorite ? Color(red: 1.0, green: 0.32, blue: 0.42) : .white.opacity(0.84))
                    }
                }
                .buttonStyle(.plain)
            }

            if entry.snapshot.durationMs > 0 {
                WidgetProgressBar(snapshot: entry.snapshot, height: 3.5)
                    .padding(.top, 12)
            }

            HStack(spacing: 0) {
                Button(intent: ToggleMusicHapticsIntent()) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(entry.snapshot.isHapticsEnabled ? .white : .white.opacity(0.45))
                        .frame(width: 38, height: 38)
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
                            .fill(Color.white.opacity(0.96))
                            .frame(width: 54, height: 54)
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(entry.palette.bottom.color)
                            .offset(x: entry.snapshot.isPlaying ? 0 : 1.5)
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
            .padding(.top, 10)
        }
        .padding(16)
        }
    }

    private func squareArtwork(side: CGFloat, cornerRadius: CGFloat) -> some View {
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
                        .foregroundStyle(.white.opacity(0.68))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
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