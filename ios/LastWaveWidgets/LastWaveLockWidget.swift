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
        .description("Track info, Canvas frame previews, and controls on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct LockWidgetView: View {
    let entry: LastWaveWidgetEntry
    @Environment(\.widgetFamily) private var family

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
        HStack(spacing: 8) {
            if let data = entry.keyframeData ?? entry.artworkData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .widgetAccentable()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 42, height: 42)
                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .bold))
                        .widgetAccentable()
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.title)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .widgetAccentable()

                Text(entry.snapshot.artist)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .opacity(0.8)

                if entry.snapshot.durationMs > 0 {
                    if entry.snapshot.isPlaying {
                        let start = entry.snapshot.updatedAt.addingTimeInterval(-Double(clampedPosition) / 1000.0)
                        let end = start.addingTimeInterval(Double(entry.snapshot.durationMs) / 1000.0)
                        if end > start {
                            ProgressView(timerInterval: start...end, countsDown: false)
                                .tint(.white)
                        } else {
                            ProgressView(value: Double(clampedPosition), total: Double(max(1, entry.snapshot.durationMs)))
                                .tint(.white)
                        }
                    } else {
                        ProgressView(value: Double(clampedPosition), total: Double(max(1, entry.snapshot.durationMs)))
                            .tint(.white)
                    }
                } else {
                    Text(entry.snapshot.qualityBadge ?? "LastWave Lossless")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .opacity(0.7)
                }
            }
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
                        .widgetAccentable()
                }
                .gaugeStyle(.accessoryCircularCapacity)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: entry.snapshot.isPlaying ? "waveform" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .widgetAccentable()
                }
            }
        }
    }

    private var inlineView: some View {
        Label(
            "\(entry.snapshot.title) — \(entry.snapshot.artist)",
            systemImage: entry.snapshot.isPlaying ? "waveform" : "pause.fill"
        )
        .widgetAccentable()
    }
}