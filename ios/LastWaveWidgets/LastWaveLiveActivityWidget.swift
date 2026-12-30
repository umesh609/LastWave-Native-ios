#if canImport(ActivityKit)
import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct LastWaveLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LastWaveNowPlayingAttributes.self) { context in
            LockScreenLiveActivityView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.78))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "lastwave://nowplaying"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityArtwork(hasArtwork: context.state.hasArtwork, size: 48, cornerRadius: 10)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 4) {
                        if context.state.style != .minimal {
                            Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(liveActivityAccentColor(for: context.state))
                        }
                        if context.state.showQualityBadge, let badge = context.state.qualityBadge {
                            Text(shortBadge(badge))
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(liveActivityAccentColor(for: context.state))
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(secondaryLine(for: context.state))
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if context.state.showProgressBar {
                            liveProgress(for: context.state)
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
                                        .foregroundStyle(context.state.isFavorite ? .red : .white.opacity(0.8))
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
                        .foregroundStyle(liveActivityAccentColor(for: context.state))
                } else {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(liveActivityAccentColor(for: context.state))
                }
            } minimal: {
                Image(systemName: context.state.isPlaying ? "waveform" : "music.note")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(liveActivityAccentColor(for: context.state))
            }
            .widgetURL(URL(string: "lastwave://nowplaying"))
        }
    }
}

private struct LockScreenLiveActivityView: View {
    let state: LastWaveNowPlayingAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                LiveActivityArtwork(hasArtwork: state.hasArtwork, size: 46, cornerRadius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(secondaryLine(for: state))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if state.showQualityBadge, let badge = state.qualityBadge {
                    Text(shortBadge(badge))
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(liveActivityAccentColor(for: state))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(liveActivityAccentColor(for: state).opacity(0.2)))
                }
            }
            if state.showProgressBar {
                liveProgress(for: state)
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
                            .foregroundStyle(state.isFavorite ? .red : .white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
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
               let data = try? Data(contentsOf: url),
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.14)
                    Image(systemName: "music.note")
                        .font(.system(size: max(10, size * 0.44), weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private func liveActivityAccentColor(for state: LastWaveNowPlayingAttributes.ContentState) -> Color {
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
private func liveProgress(for state: LastWaveNowPlayingAttributes.ContentState) -> some View {
    if state.durationMs > 0 {
        let clampedPos = min(max(0, state.positionMs), state.durationMs)
        if state.isPlaying {
            let start = state.updatedAt.addingTimeInterval(-Double(clampedPos) / 1000.0)
            let end = start.addingTimeInterval(Double(state.durationMs) / 1000.0)
            if end > start {
                ProgressView(timerInterval: start...end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(liveActivityAccentColor(for: state))
            } else {
                ProgressView(value: Double(clampedPos), total: Double(max(1, state.durationMs)))
                    .tint(liveActivityAccentColor(for: state))
            }
        } else {
            ProgressView(value: Double(clampedPos), total: Double(max(1, state.durationMs)))
                .tint(liveActivityAccentColor(for: state))
        }
    }
}
#endif