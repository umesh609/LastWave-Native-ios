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

    private var rectangularView: some View {
        HStack(spacing: 9) {
            if let data = entry.artworkData ?? entry.keyframeData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                    )
                    .widgetAccentable()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 44, height: 44)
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

                Text(displaySubtitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .opacity(0.82)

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
                            .tint(.white)
                            .scaleEffect(x: 1, y: 0.7, anchor: .center)
                        } else {
                            ProgressView(value: Double(clampedPosition), total: Double(max(1, entry.snapshot.durationMs)))
                                .tint(.white)
                                .scaleEffect(x: 1, y: 0.7, anchor: .center)
                        }
                    } else {
                        ProgressView(value: Double(clampedPosition), total: Double(max(1, entry.snapshot.durationMs)))
                            .tint(.white)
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

    private var circularView: some View {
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