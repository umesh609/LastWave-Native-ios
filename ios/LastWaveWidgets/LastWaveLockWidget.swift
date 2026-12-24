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

    // MARK: Rectangular Lock Widget (with Canvas frame / artwork preview)

    private var rectangularView: some View {
        HStack(spacing: 8) {
            // Lock Screen Canvas keyframe / artwork thumb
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
                    ProgressView(value: Double(entry.snapshot.positionMs), total: Double(entry.snapshot.durationMs))
                        .tint(.white)
                } else {
                    Text(entry.snapshot.qualityBadge ?? "LastWave Lossless")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .opacity(0.7)
                }
            }
        }
    }

    // MARK: Circular Lock Widget

    private var circularView: some View {
        ZStack {
            if entry.snapshot.durationMs > 0 {
                Gauge(
                    value: Double(entry.snapshot.positionMs),
                    in: 0...Double(entry.snapshot.durationMs)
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

    // MARK: Inline Lock Widget

    private var inlineView: some View {
        Label(
            "\(entry.snapshot.title) — \(entry.snapshot.artist)",
            systemImage: entry.snapshot.isPlaying ? "waveform" : "pause.fill"
        )
        .widgetAccentable()
    }
}
