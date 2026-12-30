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
        .description("Control playback, feel haptics, and view Canvas keyframes on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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

    var body: some View {
        ZStack {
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
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.07, blue: 0.14), Color(red: 0.12, green: 0.15, blue: 0.28)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if renderingMode == .fullColor {
                RadialGradient(
                    colors: [Color.blue.opacity(0.22), Color.purple.opacity(0.15), Color.clear],
                    center: .topLeading,
                    startRadius: 5,
                    endRadius: 220
                )
            }
        }
    }

    @ViewBuilder
    private var liveProgressBar: some View {
        if entry.snapshot.durationMs > 0 {
            let clampedPos = min(max(0, entry.snapshot.positionMs), entry.snapshot.durationMs)
            if entry.snapshot.isPlaying {
                let start = entry.snapshot.updatedAt.addingTimeInterval(-Double(clampedPos) / 1000.0)
                let end = start.addingTimeInterval(Double(entry.snapshot.durationMs) / 1000.0)
                if end > start {
                    ProgressView(timerInterval: start...end, countsDown: false)
                        .tint(.cyan)
                } else {
                    ProgressView(value: Double(clampedPos), total: Double(max(1, entry.snapshot.durationMs)))
                        .tint(.cyan)
                }
            } else {
                ProgressView(value: Double(clampedPos), total: Double(max(1, entry.snapshot.durationMs)))
                    .tint(.cyan)
            }
        }
    }

    private var smallWidgetView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                artworkView(size: 44)
                Spacer()
                Button(intent: PlayPauseIntent()) {
                    Image(systemName: entry.snapshot.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.title)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }

            liveProgressBar
        }
        .padding(12)
    }

    private var mediumWidgetView: some View {
        HStack(spacing: 14) {
            artworkView(size: 96)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    if let badge = entry.snapshot.qualityBadge {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.cyan)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.cyan.opacity(0.2)))
                            .lineLimit(1)
                    }
                    Spacer()
                    if entry.snapshot.isHapticsEnabled {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.cyan)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.snapshot.title)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }

                liveProgressBar

                HStack(spacing: 16) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 28, minHeight: 28)
                    }
                    .buttonStyle(.plain)

                    Button(intent: PlayPauseIntent()) {
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 32, minHeight: 28)
                    }
                    .buttonStyle(.plain)

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 28, minHeight: 28)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: ToggleFavoriteIntent()) {
                        Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(entry.snapshot.isFavorite ? .red : .white.opacity(0.8))
                            .frame(minWidth: 28, minHeight: 28)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
    }

    private var largeWidgetView: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                artworkView(size: nil)
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.snapshot.title)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(14)
            }

            HStack {
                if let badge = entry.snapshot.qualityBadge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.cyan.opacity(0.2)))
                }
                Spacer()
                Text("LastWave Lossless")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }

            liveProgressBar

            HStack(spacing: 24) {
                Button(intent: PreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(intent: PlayPauseIntent()) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 52, height: 52)
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
        }
        .padding(16)
    }

    private func artworkView(size: CGFloat?) -> some View {
        let iconSize = size.map { $0 * 0.4 } ?? 32
        return Group {
            if let data = entry.keyframeData ?? entry.artworkData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.blue.opacity(0.6), .purple.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: iconSize, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size != nil ? 14 : 18, style: .continuous))
    }
}