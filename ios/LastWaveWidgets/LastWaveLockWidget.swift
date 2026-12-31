import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct LastWaveLockWidget: Widget {
    let kind: String = "com.lastwave.ios.lockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LastWaveTimelineProvider()) { entry in
            LockWidgetView(entry: entry)
        }
        .configurationDisplayName("LastWave Lock Screen")
        .description("Track info, artwork preview, and playback progress on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct LockWidgetView: View {
    let entry: LastWaveWidgetEntry
    @Environment(\.widgetFamily) private var family

    private var activeTheme: WidgetInterfaceTheme {
        entry.snapshot.interfaceTheme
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

    private var spotifyGreen: Color {
        Color(.sRGB, red: 29.0 / 255.0, green: 185.0 / 255.0, blue: 84.0 / 255.0, opacity: 1.0)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                rectangularView
            case .accessoryCircular:
                circularView
            case .accessoryInline:
                inlineView
            default:
                rectangularView
            }
        }
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "lastwave://nowplaying"))
    }

    private var clampedPosition: Int64 {
        guard entry.snapshot.durationMs > 0 else { return 0 }
        return min(max(0, entry.snapshot.positionMs), entry.snapshot.durationMs)
    }

    private var lockArtworkRadius: CGFloat {
        switch activeTheme {
        case .appleMusic: return 9
        case .liquidGlass: return 11
        case .waves: return 22
        case .spotify: return 5
        }
    }

    private var lockProgressTint: Color {
        switch activeTheme {
        case .appleMusic: return .white
        case .liquidGlass: return entry.palette.wavesAccentColor
        case .waves: return entry.palette.wavesAccentColor
        case .spotify: return spotifyGreen
        }
    }

    private var rectangularView: some View {
        let radius = lockArtworkRadius
        return HStack(spacing: 9) {
            if let data = entry.artworkData ?? entry.keyframeData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                Color.white.opacity(activeTheme == .liquidGlass || activeTheme == .waves ? 0.36 : 0.22),
                                lineWidth: activeTheme == .liquidGlass || activeTheme == .waves ? 1.1 : 0.6
                            )
                    )
                    .widgetAccentable()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 44, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .strokeBorder(Color.white.opacity(activeTheme == .liquidGlass ? 0.34 : 0.14), lineWidth: 0.7)
                        )
                    Image(systemName: entry.snapshot.isPlaying ? "waveform" : "music.note")
                        .font(.system(size: 18, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .widgetAccentable()
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                    .widgetAccentable()

                if activeTheme == .waves, let lyric = entry.snapshot.activeLyricLine, !lyric.isEmpty {
                    Text(lyric)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .opacity(0.86)
                } else {
                    Text(displaySubtitle)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .opacity(0.82)
                }

                if entry.snapshot.durationMs > 0 {
                    if entry.snapshot.isPlaying {
                        let start = entry.snapshot.updatedAt.addingTimeInterval(-Double(clampedPosition) / 1000.0)
                        let end = start.addingTimeInterval(Double(entry.snapshot.durationMs) / 1000.0)
                        if end > start {
                            ProgressView(timerInterval: start...end, countsDown: false) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .tint(lockProgressTint)
                            .scaleEffect(x: 1, y: 0.7, anchor: .center)
                        } else {
                            ProgressView(value: Double(clampedPosition), total: Double(max(1, entry.snapshot.durationMs)))
                                .tint(lockProgressTint)
                                .scaleEffect(x: 1, y: 0.7, anchor: .center)
                        }
                    } else {
                        ProgressView(value: Double(clampedPosition), total: Double(max(1, entry.snapshot.durationMs)))
                            .tint(lockProgressTint)
                            .scaleEffect(x: 1, y: 0.7, anchor: .center)
                    }
                } else if let label = LastWaveTimelineProvider.shortQualityLabel(entry.snapshot.qualityBadge) {
                    Text(label)
                        .font(.system(size: 9.5, weight: .semibold))
                        .opacity(0.72)
                }
            }
            .invalidatableContent()
        }
    }

    @ViewBuilder
    private var circularView: some View {
        switch activeTheme {
        case .appleMusic:
            ZStack {
                if entry.snapshot.durationMs > 0 {
                    Gauge(
                        value: Double(clampedPosition),
                        in: 0...Double(max(1, entry.snapshot.durationMs))
                    ) {
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .widgetAccentable()
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        Image(systemName: entry.snapshot.isPlaying ? "waveform" : "play.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                            .widgetAccentable()
                    }
                }
            }
            .invalidatableContent()

        case .liquidGlass:
            let progress = entry.snapshot.normalizedProgress(at: entry.date)
            Button(intent: PlayPauseIntent()) {
                ZStack {
                    if entry.snapshot.durationMs > 0 {
                        Gauge(value: progress, in: 0...1) {
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .contentTransition(.symbolEffect(.replace))
                                .widgetAccentable()
                        }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(entry.palette.wavesAccentColor)
                    } else {
                        ZStack {
                            AccessoryWidgetBackground()
                            Circle().strokeBorder(Color.white.opacity(0.42), lineWidth: 1.4)
                            Image(systemName: entry.snapshot.isPlaying ? "waveform" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .widgetAccentable()
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .invalidatableContent()

        case .waves:
            let progress = entry.snapshot.normalizedProgress(at: entry.date)
            Button(intent: PlayPauseIntent()) {
                ZStack {
                    if entry.snapshot.durationMs > 0 {
                        Gauge(value: progress, in: 0...1) {
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .heavy))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .contentTransition(.symbolEffect(.replace))
                                .widgetAccentable()
                        }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(entry.palette.wavesAccentColor)
                    } else {
                        ZStack {
                            AccessoryWidgetBackground()
                            Circle()
                                .strokeBorder(entry.palette.wavesAccentColor.opacity(0.65), lineWidth: 2.5)
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .heavy))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .contentTransition(.symbolEffect(.replace))
                                .widgetAccentable()
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .invalidatableContent()

        case .spotify:
            let progress = entry.snapshot.normalizedProgress(at: entry.date)
            Button(intent: PlayPauseIntent()) {
                ZStack {
                    if entry.snapshot.durationMs > 0 {
                        Gauge(value: progress, in: 0...1) {
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .contentTransition(.symbolEffect(.replace))
                                .widgetAccentable()
                        }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(spotifyGreen)
                    } else {
                        ZStack {
                            AccessoryWidgetBackground()
                            Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                                .widgetAccentable()
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .invalidatableContent()
        }
    }

    private var inlineView: some View {
        Label(
            isIdle ? "LastWave · Ready to play" : "\(entry.snapshot.title) · \(entry.snapshot.artist)",
            systemImage: entry.snapshot.isPlaying ? "waveform" : "music.note"
        )
        .widgetAccentable()
        .invalidatableContent()
    }
}