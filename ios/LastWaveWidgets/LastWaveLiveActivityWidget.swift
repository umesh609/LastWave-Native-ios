#if canImport(ActivityKit)
import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct LastWaveLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LastWaveNowPlayingAttributes.self) { context in
            let albumPalette = sampledAlbumPalette(for: context.state)
            let accent = liveActivityAccentColor(for: context.state, palette: albumPalette)
            let bgTint = albumPalette?.bottom.color.opacity(0.88) ?? Color.black.opacity(0.78)
            LockScreenLiveActivityView(state: context.state, palette: albumPalette, accent: accent)
                .activityBackgroundTint(bgTint)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "lastwave://nowplaying"))
        } dynamicIsland: { context in
            let accent = liveActivityAccentColor(for: context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityArtwork(hasArtwork: context.state.hasArtwork, size: 48, cornerRadius: 10)
                        .padding(.leading, 4)
                        .invalidatableContent()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 4) {
                        if context.state.style != .minimal {
                            Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(accent)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        if context.state.showQualityBadge, let badge = context.state.qualityBadge {
                            Text(shortBadge(badge))
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 4)
                    .invalidatableContent()
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(secondaryLine(for: context.state))
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.74))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .invalidatableContent()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if context.state.showProgressBar {
                            liveProgressWithTimestamps(for: context.state, accent: accent)
                                .invalidatableContent()
                        }
                        if context.state.showControls {
                            HStack(spacing: 24) {
                                Button(intent: PreviousTrackIntent()) {
                                    Image(systemName: "backward.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)

                                Button(intent: PlayPauseIntent()) {
                                    Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(.white)
                                        .contentTransition(.symbolEffect(.replace))
                                }
                                .buttonStyle(.plain)

                                Button(intent: NextTrackIntent()) {
                                    Image(systemName: "forward.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)

                                Button(intent: ToggleFavoriteIntent()) {
                                    Image(systemName: context.state.isFavorite ? "heart.fill" : "heart")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(context.state.isFavorite ? .red : .white.opacity(0.82))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                LiveActivityArtwork(hasArtwork: context.state.hasArtwork, size: 22, cornerRadius: 6)
            } compactTrailing: {
                if context.state.style == .minimal {
                    Image(systemName: context.state.isPlaying ? "play.fill" : "pause.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accent)
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .contentTransition(.symbolEffect(.replace))
                }
            } minimal: {
                Image(systemName: context.state.isPlaying ? "waveform" : "music.note")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .widgetURL(URL(string: "lastwave://nowplaying"))
        }
    }
}

private struct LockScreenLiveActivityView: View {
    let state: LastWaveNowPlayingAttributes.ContentState
    let palette: WidgetAmbientPalette?
    let accent: Color

    var body: some View {
        ZStack {
            if let palette {
                RadialGradient(
                    colors: [palette.top.color.opacity(0.32), .clear],
                    center: .topLeading,
                    startRadius: 8,
                    endRadius: 210
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    LiveActivityArtwork(hasArtwork: state.hasArtwork, size: 46, cornerRadius: 10)
                        .shadow(color: (palette?.top.color ?? .black).opacity(0.38), radius: 8, x: 0, y: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.title)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(secondaryLine(for: state))
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if state.showQualityBadge, let badge = state.qualityBadge {
                        Text(shortBadge(badge))
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(accent.opacity(0.20))
                                    .overlay(
                                        Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 0.6)
                                    )
                            )
                    }
                }
                .invalidatableContent()

                if state.showProgressBar {
                    liveProgressWithTimestamps(for: state, accent: accent)
                        .invalidatableContent()
                }

                if state.showControls {
                    HStack(spacing: 26) {
                        Button(intent: PreviousTrackIntent()) {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        Button(intent: PlayPauseIntent()) {
                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.plain)
                        Button(intent: NextTrackIntent()) {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button(intent: ToggleFavoriteIntent()) {
                            Image(systemName: state.isFavorite ? "heart.fill" : "heart")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(state.isFavorite ? .red : .white.opacity(0.82))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.6
                )
        )
    }
}

private struct LiveActivityArtwork: View {
    let hasArtwork: Bool
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if hasArtwork,
               let url = AppGroupSync.shared.widgetArtworkURL() ?? AppGroupSync.shared.canvasKeyframeURL(),
               let raw = try? Data(contentsOf: url),
               !raw.isEmpty {
                let data = raw.count <= 160_000
                    ? raw
                    : (LastWaveTimelineProvider.downsampleImageData(raw, maxPixel: 240) ?? raw)
                if let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    fallbackArtwork
                }
            } else {
                fallbackArtwork
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.35), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.6
                )
        )
    }

    private var fallbackArtwork: some View {
        ZStack {
            Color.white.opacity(0.14)
            Image(systemName: "music.note")
                .font(.system(size: max(10, size * 0.44), weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

private func sampledAlbumPalette(for state: LastWaveNowPlayingAttributes.ContentState) -> WidgetAmbientPalette? {
    guard state.style == .albumTint,
          state.hasArtwork,
          let url = AppGroupSync.shared.widgetArtworkURL() ?? AppGroupSync.shared.canvasKeyframeURL(),
          let raw = try? Data(contentsOf: url),
          !raw.isEmpty else {
        return nil
    }
    let data = raw.count <= 160_000
        ? raw
        : (LastWaveTimelineProvider.downsampleImageData(raw, maxPixel: 120) ?? raw)
    let palette = LastWaveTimelineProvider.extractPalette(from: data)
    return palette == .fallback ? nil : palette
}

private func liveActivityAccentColor(
    for state: LastWaveNowPlayingAttributes.ContentState,
    palette: WidgetAmbientPalette? = nil
) -> Color {
    if state.style == .albumTint, let resolved = palette ?? sampledAlbumPalette(for: state) {
        let top = resolved.top
        let peak = max(top.r, max(top.g, top.b))
        let gain = peak > 0.001 ? max(1.0, 0.84 / peak) : 1.0
        return Color(
            .sRGB,
            red: min(1.0, top.r * gain),
            green: min(1.0, top.g * gain),
            blue: min(1.0, top.b * gain),
            opacity: 1.0
        )
    }
    switch state.style {
    case .minimal: return .white
    case .waveform: return .cyan
    case .albumTint: return Color(red: 0.78, green: 0.96, blue: 0.16)
    case .compactPill: return .green
    }
}

private func secondaryLine(for state: LastWaveNowPlayingAttributes.ContentState) -> String {
    if state.showLyricsSnippet, let lyric = state.lyricLine, !lyric.isEmpty {
        return lyric
    }
    return state.artist
}

private func shortBadge(_ raw: String) -> String {
    if raw.localizedCaseInsensitiveContains("atmos") { return "ATMOS" }
    if raw.localizedCaseInsensitiveContains("192") { return "24/192" }
    if raw.localizedCaseInsensitiveContains("96") { return "24/96" }
    if raw.localizedCaseInsensitiveContains("lossless") { return "FLAC" }
    if raw.localizedCaseInsensitiveContains("320") { return "320k" }
    return "HQ"
}

@MainActor
@ViewBuilder
private func liveProgressWithTimestamps(for state: LastWaveNowPlayingAttributes.ContentState, accent: Color) -> some View {
    if state.durationMs > 0 {
        let clampedPos = min(max(0, state.positionMs), state.durationMs)
        let start = state.updatedAt.addingTimeInterval(-Double(clampedPos) / 1000.0)
        let end = start.addingTimeInterval(Double(state.durationMs) / 1000.0)
        let needsHours = state.durationMs >= 3_600_000

        VStack(spacing: 4) {
            if state.isPlaying, end > start {
                ProgressView(timerInterval: start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .labelsHidden()
                .tint(accent)
            } else {
                ProgressView(value: Double(clampedPos), total: Double(max(1, state.durationMs)))
                    .labelsHidden()
                    .tint(accent)
            }

            HStack(spacing: 4) {
                if state.isPlaying, end > start {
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
                    Text(formatActivityTime(clampedPos))
                    Spacer(minLength: 4)
                    Text("-\(formatActivityTime(max(0, state.durationMs - clampedPos)))")
                }
            }
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.72))
        }
    }
}

private func formatActivityTime(_ ms: Int64) -> String {
    let totalSeconds = max(0, Int(ms / 1000))
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let seconds = totalSeconds % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%d:%02d", minutes, seconds)
}
#endif