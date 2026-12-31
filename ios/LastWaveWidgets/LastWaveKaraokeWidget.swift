import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct LastWaveKaraokeWidget: Widget {
    let kind: String = "com.lastwave.ios.karaokeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LastWaveTimelineProvider()) { entry in
            KaraokeWidgetView(entry: entry)
        }
        .configurationDisplayName("LastWave Karaoke")
        .description("Live synced lyrics and playback controls matched to your UI style.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct KaraokeWidgetView: View {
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

    private var isIdle: Bool {
        entry.snapshot.trackId == nil
    }

    private var useCustomBackground: Bool {
        renderingMode == .fullColor && showsBackground
    }

    private var effectivePalette: WidgetAmbientPalette {
        isIdle ? .fallback : entry.palette
    }

    private var primaryImage: UIImage? {
        guard let data = entry.artworkData ?? entry.keyframeData else { return nil }
        return UIImage(data: data)
    }

    private var activeLyric: String? {
        let trimmed = entry.snapshot.activeLyricLine?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    private var nextLyric: String? {
        let trimmed = entry.snapshot.activeLyricNextLine?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed?.isEmpty == false) ? trimmed : nil
    }

    private var spotifyGreen: Color {
        Color(.sRGB, red: 29.0 / 255.0, green: 185.0 / 255.0, blue: 84.0 / 255.0, opacity: 1.0)
    }

    private var spotifyDarkBg: Color {
        Color(.sRGB, red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 18.0 / 255.0, opacity: 1.0)
    }

    var body: some View {
        Group {
            switch activeTheme {
            case .waves:
                wavesKaraokeView
            case .liquidGlass:
                liquidGlassKaraokeView
            case .spotify:
                spotifyKaraokeView
            case .appleMusic:
                appleKaraokeView
            }
        }
        .containerBackground(for: .widget) {
            backdropView
        }
        .widgetURL(URL(string: "lastwave://nowplaying"))
    }

    @ViewBuilder
    private var backdropView: some View {
        if useCustomBackground {
            let p = effectivePalette
            switch activeTheme {
            case .waves:
                ZStack {
                    p.wavesTonalBackdrop
                    RadialGradient(
                        colors: [p.wavesAccentColor.opacity(0.24), .clear],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: 240
                    )
                }
            case .liquidGlass:
                ZStack {
                    Color(.sRGB, red: 0.04, green: 0.045, blue: 0.065, opacity: 1.0)
                    RadialGradient(
                        colors: [p.wavesAccentColor.opacity(0.38), p.mid.color.opacity(0.22), .clear],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 230
                    )
                }
            case .spotify:
                spotifyDarkBg
            case .appleMusic:
                LinearGradient(
                    stops: [
                        .init(color: p.top.color, location: 0.0),
                        .init(color: p.mid.color, location: 0.52),
                        .init(color: p.bottom.color, location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        } else {
            Color.clear
        }
    }

    private var wavesKaraokeView: some View {
        let p = effectivePalette
        let accent = p.wavesAccentColor
        let onAccent = p.wavesOnAccentColor
        let progress = entry.snapshot.normalizedProgress(at: entry.date)
        let isCompactType = !dynamicTypeSize.isAccessibilitySize
        let artSide: CGFloat = family == .systemLarge ? (isCompactType ? 54 : 44) : 36

        return VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 6) {
            HStack(spacing: 10) {
                ZStack {
                    if let image = primaryImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color.white.opacity(0.12)
                            Image(systemName: "music.note")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                .frame(width: artSide, height: artSide)
                .clipShape(Circle())
                .overlay {
                    Circle()
                        .stroke(Color.white.opacity(0.16), lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: max(0.02, progress))
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(isIdle ? "Ready to play" : entry.snapshot.title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(isIdle ? "Open LastWave" : entry.snapshot.artist)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .invalidatableContent()

                Spacer(minLength: 4)

                if entry.snapshot.isShuffleEnabled == true {
                    Image(systemName: "shuffle")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(accent)
                        .padding(6)
                        .background(Circle().fill(accent.opacity(0.20)))
                        .widgetAccentable()
                }

                Text(Date(), style: .time)
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: family == .systemLarge ? 8 : 4) {
                if let activeLyric {
                    HStack(alignment: .top, spacing: 8) {
                        Capsule(style: .continuous)
                            .fill(accent)
                            .frame(width: 3.5)
                            .padding(.vertical, 2)
                            .widgetAccentable()
                        VStack(alignment: .leading, spacing: family == .systemLarge ? 6 : 3) {
                            Text(activeLyric)
                                .font(.system(size: family == .systemLarge ? (isCompactType ? 19 : 16) : 14.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .lineLimit(family == .systemLarge ? 3 : 2)
                                .minimumScaleFactor(0.72)
                                .widgetAccentable()
                            if let nextLyric {
                                Text(nextLyric)
                                    .font(.system(size: family == .systemLarge ? (isCompactType ? 14.5 : 13) : 12, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.48))
                                    .lineLimit(family == .systemLarge ? 2 : 1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isIdle ? "Synced Lyrics" : entry.snapshot.title)
                            .font(.system(size: family == .systemLarge ? 17 : 14, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.78)
                        Text(isIdle ? "Play a track to see live lyrics here." : "Waiting for synced lyric lines…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, family == .systemLarge ? 10 : 6)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(useCustomBackground ? p.wavesTonalSurface : Color.white.opacity(0.10))
            )
            .invalidatableContent()

            HStack(spacing: 12) {
                Button(intent: PreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: family == .systemLarge ? 34 : 30, height: family == .systemLarge ? 34 : 30)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)

                Button(intent: PlayPauseIntent()) {
                    ZStack {
                        Circle()
                            .fill(useCustomBackground ? accent : Color.white.opacity(0.24))
                            .frame(width: family == .systemLarge ? 40 : 34, height: family == .systemLarge ? 40 : 34)
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(useCustomBackground ? onAccent : .white)
                            .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                            .widgetAccentable()
                    }
                }
                .buttonStyle(.plain)

                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: family == .systemLarge ? 34 : 30, height: family == .systemLarge ? 34 : 30)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button(intent: ToggleFavoriteIntent()) {
                    Image(systemName: entry.snapshot.isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(entry.snapshot.isFavorite ? accent : .white.opacity(0.78))
                        .frame(width: family == .systemLarge ? 34 : 30, height: family == .systemLarge ? 34 : 30)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                        .widgetAccentable()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(family == .systemLarge ? 14 : 11)
    }

    private var liquidGlassKaraokeView: some View {
        let p = effectivePalette
        let glow = p.wavesAccentColor
        return VStack(alignment: .leading, spacing: 10) {
            appleHeader(playFill: Color.white.opacity(0.22), playForeground: .white, cornerRadius: 12)
            lyricsBody(accentColor: glow)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.36), lineWidth: 0.8)
                        )
                )
        }
        .padding(13)
    }

    private var spotifyKaraokeView: some View {
        let green = spotifyGreen
        return VStack(alignment: .leading, spacing: 10) {
            appleHeader(playFill: useCustomBackground ? green : Color.white.opacity(0.22), playForeground: useCustomBackground ? .black : .white, cornerRadius: 6)
            lyricsBody(accentColor: green)
            if !isUniversalGuest {
                HStack {
                    Spacer()
                    Button(intent: ToggleFavoriteIntent()) {
                        Image(systemName: entry.snapshot.isFavorite ? "checkmark.circle.fill" : "plus.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(entry.snapshot.isFavorite ? green : Color.white.opacity(0.75))
                            .widgetAccentable()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
    }

    private var appleKaraokeView: some View {
        let p = effectivePalette
        return VStack(alignment: .leading, spacing: 10) {
            appleHeader(
                playFill: useCustomBackground ? Color.white.opacity(0.95) : Color.white.opacity(0.20),
                playForeground: useCustomBackground ? p.bottom.color : .white,
                cornerRadius: 9
            )
            Spacer(minLength: 2)
            lyricsBody(accentColor: .white)
            Spacer(minLength: 2)
        }
        .padding(14)
    }

    private func appleHeader(playFill: Color, playForeground: Color, cornerRadius: CGFloat) -> some View {
        HStack(spacing: 10) {
            Group {
                if let image = primaryImage {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.white.opacity(0.12)
                        Image(systemName: "quote.bubble.fill")
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .widgetAccentable()

            VStack(alignment: .leading, spacing: 1) {
                Text(isIdle ? "Ready to play" : entry.snapshot.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(isIdle ? "Open LastWave" : entry.snapshot.artist)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(intent: PlayPauseIntent()) {
                ZStack {
                    Circle()
                        .fill(playFill)
                        .frame(width: 34, height: 34)
                    Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(playForeground)
                        .offset(x: entry.snapshot.isPlaying ? 0 : 1)
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func lyricsBody(accentColor: Color) -> some View {
        if let activeLyric {
            VStack(alignment: .leading, spacing: 5) {
                Text(activeLyric)
                    .font(.system(size: family == .systemLarge ? 20 : 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(family == .systemLarge ? 4 : 2)
                    .minimumScaleFactor(0.75)
                    .widgetAccentable()
                if let nextLyric {
                    Text(nextLyric)
                        .font(.system(size: family == .systemLarge ? 14 : 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.50))
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                }
            }
        } else {
            Text(isIdle ? "Play a track to follow live lyrics here." : "No synced lyrics for this track yet.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(accentColor.opacity(0.75))
                .lineLimit(2)
        }
    }
}