import AppIntents
import ImageIO
import SwiftUI
import UIKit
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

public struct LivePlaybackEntry: TimelineEntry, Sendable {
    public let date: Date
    public let state: LivePlaybackState
    public let artworkData: Data?
    public let palette: WidgetAmbientPalette

    public init(
        date: Date,
        state: LivePlaybackState,
        artworkData: Data? = nil,
        palette: WidgetAmbientPalette = .fallback
    ) {
        self.date = date
        self.state = state
        self.artworkData = artworkData
        self.palette = palette
    }

    public static let placeholder = LivePlaybackEntry(date: Date(), state: .previewSample)
}

public struct LivePlaybackTimelineProvider: TimelineProvider, Sendable {
    public typealias Entry = LivePlaybackEntry

    public init() {}

    public func placeholder(in context: Context) -> LivePlaybackEntry {
        .placeholder
    }

    public func getSnapshot(in context: Context, completion: @escaping @Sendable (LivePlaybackEntry) -> Void) {
        let state = LivePlaybackStateStore.shared.load()
        let artworkData = StubArtworkLoader.downsampledJPEGData(from: state.albumArtPath, maxPixel: 280)
        let palette = LastWaveTimelineProvider.extractPalette(from: artworkData)
        completion(
            LivePlaybackEntry(
                date: Date(),
                state: state,
                artworkData: artworkData,
                palette: palette
            )
        )
    }

    public func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LivePlaybackEntry>) -> Void) {
        let state = LivePlaybackStateStore.shared.load()
        let artworkData = StubArtworkLoader.downsampledJPEGData(from: state.albumArtPath, maxPixel: 280)
        let palette = LastWaveTimelineProvider.extractPalette(from: artworkData)
        let entry = LivePlaybackEntry(
            date: Date(),
            state: state,
            artworkData: artworkData,
            palette: palette
        )
        let next = Date().addingTimeInterval(state.isPlaying ? 900 : 1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct LiveNowPlayingWidget: Widget {
    let kind: String = LivePlaybackKeys.liveNowPlayingWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LivePlaybackTimelineProvider()) { entry in
            LiveNowPlayingGlassView(entry: entry)
        }
        .configurationDisplayName("Live Playback")
        .description("Liquid Glass playback deck with live progress, Up Next queue, guest switcher, speed & sleep controls.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private enum StubArtworkLoader {
    static func resolvedFileURL(for path: String?) -> URL? {
        guard let raw = path?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let url: URL
        if raw.hasPrefix("file://"), let parsed = URL(string: raw), parsed.isFileURL {
            url = parsed
        } else {
            url = URL(fileURLWithPath: raw)
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    static func downsampledCGImage(from path: String?, maxPixel: Int) -> CGImage? {
        guard let url = resolvedFileURL(for: path) else { return nil }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(32, maxPixel),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    static func downsampledJPEGData(from path: String?, maxPixel: Int) -> Data? {
        guard let cgImage = downsampledCGImage(from: path, maxPixel: maxPixel) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.80)
    }

    static func activityVisuals(path: String?, maxPixel: Int) -> (data: Data?, palette: WidgetAmbientPalette) {
        let data = downsampledJPEGData(from: path, maxPixel: maxPixel)
        let palette = LastWaveTimelineProvider.extractPalette(from: data)
        return (data, palette)
    }
}

private func stubTimerRange(
    elapsedSeconds: Double,
    durationSeconds: Double,
    isPlaying: Bool,
    updatedAt: Date
) -> ClosedRange<Date>? {
    guard isPlaying, durationSeconds.isFinite, durationSeconds > 0 else { return nil }
    let safeElapsed = elapsedSeconds.isFinite ? min(max(0, elapsedSeconds), durationSeconds) : 0
    let start = updatedAt.addingTimeInterval(-safeElapsed)
    let end = start.addingTimeInterval(durationSeconds)
    guard end > start else { return nil }
    return start...end
}

private func stubFormatSeconds(_ seconds: Double) -> String {
    let clamped = seconds.isFinite ? max(0, Int(seconds.rounded(.towardZero))) : 0
    let hours = clamped / 3600
    let minutes = (clamped % 3600) / 60
    let secs = clamped % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}

private func stubFormatSpeed(_ speed: Double?) -> String {
    guard let speed, speed.isFinite, speed > 0 else { return "1x" }
    if abs(speed - 1.0) <= 0.01 { return "1x" }
    if abs(speed - speed.rounded()) < 0.01 {
        return "\(Int(speed.rounded()))x"
    }
    if abs((speed * 10) - (speed * 10).rounded()) < 0.01 {
        return String(format: "%.1fx", speed)
    }
    return String(format: "%.2fx", speed)
}

private func stubGuestDisplayName(for bundleID: String?) -> String? {
    guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    let lower = raw.lowercased()
    if lower.contains("spotify") { return "Spotify" }
    if lower.contains("youtube") { return "YouTube" }
    if lower.contains("lastwave") { return "LastWave" }
    if lower.contains("soundcloud") { return "SoundCloud" }
    if lower.contains("apple.music") { return "Music" }
    let component = raw.split(separator: ".").last.map(String.init) ?? raw
    return component.prefix(1).uppercased() + component.dropFirst()
}

private func stubLuminousAccent(from palette: WidgetAmbientPalette, isIdle: Bool = false) -> Color {
    if isIdle || palette == .fallback {
        return Color(.sRGB, red: 0.56, green: 0.72, blue: 1.0, opacity: 1.0)
    }
    return palette.wavesAccentColor
}

private struct LiveNowPlayingGlassView: View {
    let entry: LivePlaybackEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    private var useCustomBackground: Bool {
        renderingMode == .fullColor && showsBackground
    }

    private var isFullColor: Bool {
        renderingMode == .fullColor
    }

    private var isIdle: Bool {
        entry.state.durationSeconds <= 0 && !entry.state.isPlaying && entry.state.trackTitle == "Not Playing"
    }

    private var effectivePalette: WidgetAmbientPalette {
        isIdle ? .fallback : entry.palette
    }

    private var accentColor: Color {
        stubLuminousAccent(from: effectivePalette, isIdle: isIdle)
    }

    private var artworkImage: UIImage? {
        guard let data = entry.artworkData else { return nil }
        return UIImage(data: data)
    }

    private var upNextItems: [MiniQueueItem] {
        entry.state.upNext ?? []
    }

    private var availableGuestItems: [GuestSourceInfo] {
        entry.state.availableGuests ?? []
    }


    var body: some View {
        Group {
            switch family {
            case .systemLarge:
                largeLayout
            default:
                mediumLayout
            }
        }
        .widgetURL(URL(string: "lastwave://nowplaying"))
        .containerBackground(for: .widget) {
            if useCustomBackground {
                StubLiquidBackdrop(palette: effectivePalette, accent: accentColor)
            } else {
                Color.clear
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            StubArtworkTile(
                image: artworkImage,
                size: 94,
                cornerRadius: 17,
                palette: effectivePalette,
                showAura: useCustomBackground
            )
            .invalidatableContent()

            VStack(alignment: .leading, spacing: 4.5) {
                HStack(spacing: 5) {
                    statusPill

                    Spacer(minLength: 2)

                    guestStrip(maxItems: 2)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.state.trackTitle)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isFullColor ? .white : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .widgetAccentable()

                    Text(entry.state.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isFullColor ? Color.white.opacity(0.76) : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .invalidatableContent()

                if entry.state.durationSeconds > 0 {
                    StubProgressDeck(
                        elapsedSeconds: entry.state.projectedElapsed(at: entry.date),
                        rawElapsedSeconds: entry.state.elapsedSeconds,
                        durationSeconds: entry.state.durationSeconds,
                        isPlaying: entry.state.isPlaying,
                        updatedAt: entry.state.updatedAt,
                        accent: accentColor,
                        isFullColor: isFullColor,
                        compact: true
                    )
                    .invalidatableContent()
                } else {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isFullColor ? 0.14 : 0.20))
                        .frame(height: 3)
                        .padding(.vertical, 3)
                }

                HStack(spacing: 6) {
                    mediumTransportDock

                    Spacer(minLength: 2)

                    StubSpeedPill(
                        speed: entry.state.playbackSpeed,
                        accent: accentColor,
                        isFullColor: isFullColor,
                        compact: true
                    )

                    StubSleepPill(
                        sleepEndDate: entry.state.sleepEndDate,
                        sleepAtEndOfTrack: entry.state.sleepAtEndOfTrack,
                        referenceDate: entry.date,
                        accent: accentColor,
                        isFullColor: isFullColor,
                        compact: true
                    )
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var largeLayout: some View {
        GeometryReader { proxy in
            let hasQueue = !upNextItems.isEmpty
            let maxQueueRows = proxy.size.height < 328 ? 2 : 3
            let artSide = hasQueue
                ? 58.0
                : min(124.0, max(88.0, floor(proxy.size.height * 0.34)))

            VStack(spacing: hasQueue ? 8 : 10) {
                HStack(spacing: 6) {
                    statusPill

                    Spacer(minLength: 4)

                    guestStrip(maxItems: 3)
                }

                if hasQueue {
                    HStack(spacing: 12) {
                        StubArtworkTile(
                            image: artworkImage,
                            size: artSide,
                            cornerRadius: 14,
                            palette: effectivePalette,
                            showAura: useCustomBackground
                        )
                        .invalidatableContent()

                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.state.trackTitle)
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(isFullColor ? .white : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .widgetAccentable()

                            Text(entry.state.artist)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(isFullColor ? Color.white.opacity(0.76) : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)

                        }

                        Spacer(minLength: 0)
                    }
                    .invalidatableContent()
                } else {
                    Spacer(minLength: 2)

                    VStack(spacing: 10) {
                        StubArtworkTile(
                            image: artworkImage,
                            size: artSide,
                            cornerRadius: 22,
                            palette: effectivePalette,
                            showAura: useCustomBackground
                        )
                        .invalidatableContent()

                        VStack(spacing: 2) {
                            Text(entry.state.trackTitle)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(isFullColor ? .white : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .widgetAccentable()

                            Text(entry.state.artist)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(isFullColor ? Color.white.opacity(0.76) : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .padding(.horizontal, 8)
                        .invalidatableContent()
                    }

                    Spacer(minLength: 2)
                }

                VStack(spacing: hasQueue ? 7 : 10) {
                    if entry.state.durationSeconds > 0 {
                        StubProgressDeck(
                            elapsedSeconds: entry.state.projectedElapsed(at: entry.date),
                            rawElapsedSeconds: entry.state.elapsedSeconds,
                            durationSeconds: entry.state.durationSeconds,
                            isPlaying: entry.state.isPlaying,
                            updatedAt: entry.state.updatedAt,
                            accent: accentColor,
                            isFullColor: isFullColor,
                            compact: hasQueue
                        )
                        .invalidatableContent()
                    } else {
                        Text("Start playing in LastWave or a guest app")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isFullColor ? Color.white.opacity(0.62) : .secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 10) {
                        StubSpeedPill(
                            speed: entry.state.playbackSpeed,
                            accent: accentColor,
                            isFullColor: isFullColor,
                            compact: false
                        )

                        Spacer(minLength: 2)

                        largeTransportDock

                        Spacer(minLength: 2)

                        StubSleepPill(
                            sleepEndDate: entry.state.sleepEndDate,
                            sleepAtEndOfTrack: entry.state.sleepAtEndOfTrack,
                            referenceDate: entry.date,
                            accent: accentColor,
                            isFullColor: isFullColor,
                            compact: hasQueue
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, hasQueue ? 9 : 11)
                .background(
                    StubGlassPlate(
                        cornerRadius: 20,
                        accent: accentColor,
                        isFullColor: isFullColor
                    )
                )

                if hasQueue {
                    StubUpNextSection(
                        items: Array(upNextItems.prefix(maxQueueRows)),
                        accent: accentColor,
                        isFullColor: isFullColor
                    )
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func guestStrip(maxItems: Int) -> some View {
        if !availableGuestItems.isEmpty {
            HStack(spacing: 4) {
                ForEach(Array(availableGuestItems.prefix(maxItems))) { guest in
                    let isSelected = (guest.id == entry.state.activeGuestBundleID)
                        || (guest.bundleName == entry.state.activeGuestBundleID)
                    StubGuestSwitchPill(
                        bundleID: guest.id,
                        title: guest.displayName,
                        isSelected: isSelected,
                        accent: accentColor,
                        isFullColor: isFullColor
                    )
                }
            }
        } else if let bundleID = entry.state.activeGuestBundleID,
                  !bundleID.isEmpty,
                  let guestName = stubGuestDisplayName(for: bundleID) {
            StubGuestSwitchPill(
                bundleID: bundleID,
                title: guestName,
                isSelected: true,
                accent: accentColor,
                isFullColor: isFullColor
            )
        }
    }

    private var statusPill: some View {
        HStack(spacing: 4.5) {
            Image(systemName: entry.state.isPlaying ? "waveform" : (isIdle ? "music.note" : "pause.fill"))
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(accentColor)
                .widgetAccentable()

            Text(entry.state.isPlaying ? "PLAYING" : (isIdle ? "IDLE" : "PAUSED"))
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(isFullColor ? Color.white.opacity(0.88) : .primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 3.5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.white.opacity(isFullColor ? 0.12 : 0.14))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.32), Color.white.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.7
                        )
                )
        )
    }

    private var mediumTransportDock: some View {
        HStack(spacing: 8) {
            Button(intent: PreviousTrackIntent()) {
                ZStack {
                    StubGlassCircle(accent: accentColor, isProminent: false, isFullColor: isFullColor)
                        .frame(width: 28, height: 28)
                    Image(systemName: "backward.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(isFullColor ? .white : .primary)
                }
            }
            .buttonStyle(.plain)

            Button(intent: PlayPauseIntent()) {
                ZStack {
                    StubGlassCircle(accent: accentColor, isProminent: true, isFullColor: isFullColor)
                        .frame(width: 34, height: 34)
                    Image(systemName: entry.state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13.5, weight: .heavy))
                        .foregroundStyle(useCustomBackground ? Color.black : .white)
                        .offset(x: entry.state.isPlaying ? 0 : 1)
                        .contentTransition(.symbolEffect(.replace))
                        .widgetAccentable()
                }
            }
            .buttonStyle(.plain)

            Button(intent: NextTrackIntent()) {
                ZStack {
                    StubGlassCircle(accent: accentColor, isProminent: false, isFullColor: isFullColor)
                        .frame(width: 28, height: 28)
                    Image(systemName: "forward.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(isFullColor ? .white : .primary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var largeTransportDock: some View {
        HStack(spacing: 16) {
            Button(intent: PreviousTrackIntent()) {
                ZStack {
                    StubGlassCircle(accent: accentColor, isProminent: false, isFullColor: isFullColor)
                        .frame(width: 34, height: 34)
                    Image(systemName: "backward.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(isFullColor ? .white : .primary)
                }
            }
            .buttonStyle(.plain)

            Button(intent: PlayPauseIntent()) {
                ZStack {
                    StubGlassCircle(accent: accentColor, isProminent: true, isFullColor: isFullColor)
                        .frame(width: 44, height: 44)
                    Image(systemName: entry.state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16.5, weight: .heavy))
                        .foregroundStyle(useCustomBackground ? Color.black : .white)
                        .offset(x: entry.state.isPlaying ? 0 : 1.5)
                        .contentTransition(.symbolEffect(.replace))
                        .widgetAccentable()
                }
            }
            .buttonStyle(.plain)

            Button(intent: NextTrackIntent()) {
                ZStack {
                    StubGlassCircle(accent: accentColor, isProminent: false, isFullColor: isFullColor)
                        .frame(width: 34, height: 34)
                    Image(systemName: "forward.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(isFullColor ? .white : .primary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private struct StubLiquidBackdrop: View {
    let palette: WidgetAmbientPalette
    let accent: Color

    var body: some View {
        ZStack {
            Color(.sRGB, red: 0.045, green: 0.048, blue: 0.068, opacity: 1.0)

            RadialGradient(
                colors: [
                    palette.top.color.opacity(0.68),
                    palette.mid.color.opacity(0.32),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 8,
                endRadius: 260
            )

            RadialGradient(
                colors: [
                    accent.opacity(0.24),
                    palette.bottom.color.opacity(0.45),
                    Color.clear
                ],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: 240
            )

            LinearGradient(
                colors: [
                    Color.white.opacity(0.11),
                    Color.white.opacity(0.03),
                    Color.black.opacity(0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

private struct StubGlassPlate: View {
    let cornerRadius: CGFloat
    let accent: Color
    let isFullColor: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(isFullColor ? 0.14 : 0.16),
                        accent.opacity(isFullColor ? 0.08 : 0.05),
                        Color.white.opacity(isFullColor ? 0.04 : 0.08)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.34),
                                Color.white.opacity(0.09),
                                Color.black.opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
    }
}

private struct StubGlassCircle: View {
    let accent: Color
    let isProminent: Bool
    let isFullColor: Bool

    var body: some View {
        Group {
            if isProminent && isFullColor {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white, accent.opacity(0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.60), lineWidth: 0.8)
                    )
                    .shadow(color: accent.opacity(0.35), radius: 8, x: 0, y: 3)
            } else {
                Circle()
                    .fill(Color.white.opacity(isFullColor ? 0.12 : 0.16))
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.34), Color.white.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.75
                            )
                    )
            }
        }
    }
}

private struct StubArtworkTile: View {
    let image: UIImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    let palette: WidgetAmbientPalette
    let showAura: Bool

    var body: some View {
        ZStack {
            if showAura {
                RoundedRectangle(cornerRadius: cornerRadius + 4, style: .continuous)
                    .fill(palette.top.color.opacity(0.42))
                    .frame(width: size * 0.90, height: size * 0.90)
                    .blur(radius: 14)
                    .offset(y: 4)
            }

            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .widgetAccentable()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [palette.top.color.opacity(0.65), palette.mid.color.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: max(14, size * 0.36), weight: .bold))
                            .foregroundStyle(.white.opacity(0.88))
                            .widgetAccentable()
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.40), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            )
            .shadow(color: Color.black.opacity(showAura ? 0.34 : 0), radius: 10, x: 0, y: 5)
        }
    }
}

private struct StubGuestSwitchPill: View {
    let bundleID: String
    let title: String
    let isSelected: Bool
    let accent: Color
    let isFullColor: Bool

    var body: some View {
        Button(intent: SwitchGuestIntent(bundleID: bundleID)) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isSelected ? accent : Color.white.opacity(0.38))
                    .frame(width: 5, height: 5)
                Text(title)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(isFullColor ? Color.white.opacity(isSelected ? 0.96 : 0.72) : .primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? accent.opacity(isFullColor ? 0.22 : 0.16) : Color.white.opacity(isFullColor ? 0.10 : 0.12))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isSelected ? accent.opacity(0.55) : Color.white.opacity(0.24), lineWidth: 0.65)
                    )
            )
            .widgetAccentable()
        }
        .buttonStyle(.plain)
    }
}

private struct StubSpeedPill: View {
    let speed: Double?
    let accent: Color
    let isFullColor: Bool
    let compact: Bool

    private var isCustom: Bool {
        guard let speed, speed.isFinite else { return false }
        return abs(speed - 1.0) > 0.01
    }

    var body: some View {
        Button(intent: CyclePlaybackSpeedIntent()) {
            HStack(spacing: 3) {
                if !compact || !isCustom {
                    Image(systemName: "speedometer")
                        .font(.system(size: 9, weight: .bold))
                }
                Text(stubFormatSpeed(speed))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(isCustom ? (isFullColor ? .white : .primary) : (isFullColor ? Color.white.opacity(0.78) : .secondary))
            .padding(.horizontal, compact ? 7 : 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(isCustom ? accent.opacity(isFullColor ? 0.28 : 0.20) : Color.white.opacity(isFullColor ? 0.10 : 0.14))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isCustom ? accent.opacity(0.58) : Color.white.opacity(0.22), lineWidth: 0.65)
                    )
            )
            .widgetAccentable()
        }
        .buttonStyle(.plain)
    }
}

private struct StubSleepPill: View {
    let sleepEndDate: Date?
    let sleepAtEndOfTrack: Bool?
    let referenceDate: Date
    let accent: Color
    let isFullColor: Bool
    let compact: Bool

    var body: some View {
        let now = Date()
        let activeEndDate: Date? = {
            guard let end = sleepEndDate, end > referenceDate, end > now.addingTimeInterval(1) else {
                return nil
            }
            return end
        }()
        let isActive = sleepAtEndOfTrack == true || activeEndDate != nil

        Button(intent: CycleSleepTimerIntent()) {
            HStack(spacing: 3.5) {
                Image(systemName: isActive ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isActive ? accent : (isFullColor ? Color.white.opacity(0.76) : .secondary))

                if sleepAtEndOfTrack == true {
                    Text(compact ? "Track" : "End of track")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                } else if let end = activeEndDate {
                    Text("00:00")
                        .hidden()
                        .overlay(alignment: .leading) {
                            Text(timerInterval: now...end, countsDown: true)
                                .fixedSize(horizontal: true, vertical: false)
                                .lineLimit(1)
                                .contentTransition(.numericText())
                        }
                        .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                }
            }
            .foregroundStyle(isActive ? (isFullColor ? .white : .primary) : (isFullColor ? Color.white.opacity(0.76) : .secondary))
            .padding(.horizontal, compact ? 7 : 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(isActive ? accent.opacity(isFullColor ? 0.24 : 0.18) : Color.white.opacity(isFullColor ? 0.10 : 0.14))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isActive ? accent.opacity(0.55) : Color.white.opacity(0.22), lineWidth: 0.65)
                    )
            )
            .widgetAccentable()
        }
        .buttonStyle(.plain)
    }
}

private struct StubUpNextSection: View {
    let items: [MiniQueueItem]
    let accent: Color
    let isFullColor: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text("UP NEXT")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(accent)
                    .widgetAccentable()

                Spacer(minLength: 0)

                Text("\(items.count)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(isFullColor ? Color.white.opacity(0.56) : .secondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 4) {
                ForEach(items) { item in
                    Button(intent: JumpToQueueIndexIntent(index: item.index)) {
                        HStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(isFullColor ? 0.12 : 0.16))
                                    .frame(width: 22, height: 22)
                                Text("\(max(1, item.index))")
                                    .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(accent)
                            }
                            .widgetAccentable()

                            VStack(alignment: .leading, spacing: 0.5) {
                                Text(item.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(isFullColor ? .white : .primary)
                                    .lineLimit(1)
                                Text(item.artist)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(isFullColor ? Color.white.opacity(0.68) : .secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if item.durationSeconds > 0 {
                                Text(stubFormatSeconds(item.durationSeconds))
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(isFullColor ? Color.white.opacity(0.64) : .secondary)
                            }

                            Image(systemName: "play.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(accent.opacity(0.9))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.white.opacity(isFullColor ? 0.08 : 0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct StubProgressDeck: View {
    let elapsedSeconds: Double
    let rawElapsedSeconds: Double
    let durationSeconds: Double
    let isPlaying: Bool
    let updatedAt: Date
    let accent: Color
    let isFullColor: Bool
    let compact: Bool

    var body: some View {
        let clampedElapsed = durationSeconds > 0 ? min(max(0, elapsedSeconds), durationSeconds) : 0
        let rawClamped = durationSeconds > 0 ? min(max(0, rawElapsedSeconds), durationSeconds) : 0
        let range = stubTimerRange(
            elapsedSeconds: rawClamped,
            durationSeconds: durationSeconds,
            isPlaying: isPlaying,
            updatedAt: updatedAt
        )
        let needsHours = durationSeconds >= 3600

        VStack(spacing: compact ? 3 : 4) {
            if let range {
                ProgressView(timerInterval: range, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .labelsHidden()
                .tint(accent)
                .widgetAccentable()
            } else {
                let ratio = durationSeconds > 0 ? min(1.0, max(0.0, clampedElapsed / durationSeconds)) : 0
                ProgressView(value: ratio, total: 1.0)
                    .labelsHidden()
                    .tint(accent)
                    .widgetAccentable()
            }

            HStack(spacing: 4) {
                if let range {
                    Text(needsHours ? "00:00:00" : "00:00")
                        .hidden()
                        .overlay(alignment: .leading) {
                            Text(timerInterval: range, countsDown: false)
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
                                Text(timerInterval: range, countsDown: true)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .lineLimit(1)
                                    .contentTransition(.numericText())
                            }
                        }
                } else {
                    Text(stubFormatSeconds(clampedElapsed))
                    Spacer(minLength: 4)
                    Text("-\(stubFormatSeconds(max(0, durationSeconds - clampedElapsed)))")
                }
            }
            .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(isFullColor ? Color.white.opacity(0.74) : .secondary)
        }
    }
}

#if canImport(ActivityKit)
struct MusicLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MusicLiveActivityAttributes.self) { context in
            let visuals = StubArtworkLoader.activityVisuals(path: context.state.albumArtPath, maxPixel: 132)
            let accent = context.state.isPreview
                ? Color(.sRGB, red: 0.42, green: 0.84, blue: 1.0, opacity: 1.0)
                : stubLuminousAccent(from: visuals.palette)
            let bgTint = context.state.isPreview
                ? Color(.sRGB, red: 0.08, green: 0.11, blue: 0.18, opacity: 0.90)
                : visuals.palette.bottom.color.opacity(0.86)

            LockScreenLiveBannerView(
                attributes: context.attributes,
                state: context.state,
                artworkData: visuals.data,
                palette: visuals.palette,
                accent: accent
            )
            .activityBackgroundTint(bgTint)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "lastwave://nowplaying"))
        } dynamicIsland: { context in
            let visuals = StubArtworkLoader.activityVisuals(path: context.state.albumArtPath, maxPixel: 120)
            let compactCGImage = StubArtworkLoader.downsampledCGImage(from: context.state.albumArtPath, maxPixel: 56)
            let accent = context.state.isPreview
                ? Color(.sRGB, red: 0.42, green: 0.84, blue: 1.0, opacity: 1.0)
                : stubLuminousAccent(from: visuals.palette)
            let thumbImage = visuals.data.flatMap(UIImage.init(data:))

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StubIslandArtwork(
                        image: thumbImage,
                        size: 50,
                        cornerRadius: 12,
                        accent: accent
                    )
                    .padding(.leading, 4)
                    .invalidatableContent()
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)
                            .contentTransition(.symbolEffect(.replace))

                        if context.state.isPreview {
                            StubPreviewBadge(accent: accent)
                        } else if let guest = stubGuestDisplayName(for: context.state.activeGuestBundleID) {
                            Text(guest)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.80))
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 4)
                    .invalidatableContent()
                }

                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.trackTitle)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(context.state.artist)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .invalidatableContent()
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 9) {
                        if context.state.durationSeconds > 0 {
                            StubProgressDeck(
                                elapsedSeconds: context.state.projectedElapsed(at: Date()),
                                rawElapsedSeconds: context.state.elapsedSeconds,
                                durationSeconds: context.state.durationSeconds,
                                isPlaying: context.state.isPlaying,
                                updatedAt: context.state.updatedAt,
                                accent: accent,
                                isFullColor: true,
                                compact: true
                            )
                            .invalidatableContent()
                        }

                        HStack(spacing: 24) {
                            Button(intent: PreviousTrackIntent()) {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button(intent: PlayPauseIntent()) {
                                ZStack {
                                    Capsule(style: .continuous)
                                        .fill(Color.white.opacity(0.18))
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.7)
                                        )
                                        .frame(width: 48, height: 32)

                                    Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(.white)
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .buttonStyle(.plain)

                            Button(intent: NextTrackIntent()) {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                if let compactCGImage {
                    Image(uiImage: UIImage(cgImage: compactCGImage))
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5)
                        )
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(accent.opacity(0.22))
                            .frame(width: 22, height: 22)
                        Image(systemName: "music.note")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(accent)
                    }
                }
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                    .contentTransition(.symbolEffect(.replace))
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

private struct LockScreenLiveBannerView: View {
    let attributes: MusicLiveActivityAttributes
    let state: MusicLiveActivityAttributes.ContentState
    let artworkData: Data?
    let palette: WidgetAmbientPalette
    let accent: Color

    private var artworkImage: UIImage? {
        guard let artworkData else { return nil }
        return UIImage(data: artworkData)
    }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [
                    (state.isPreview ? accent : palette.top.color).opacity(0.36),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 8,
                endRadius: 240
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    StubIslandArtwork(
                        image: artworkImage,
                        size: 50,
                        cornerRadius: 12,
                        accent: accent
                    )
                    .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 4)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.trackTitle)
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(state.artist)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if state.isPreview {
                        StubPreviewBadge(accent: accent)
                    } else if let bundleID = state.activeGuestBundleID,
                              !bundleID.isEmpty,
                              let guestName = stubGuestDisplayName(for: bundleID) {
                        StubGuestSwitchPill(
                            bundleID: bundleID,
                            title: guestName,
                            isSelected: true,
                            accent: accent,
                            isFullColor: true
                        )
                    } else {
                        Text(attributes.sourceAppName)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.70))
                            .lineLimit(1)
                    }
                }
                .invalidatableContent()

                if state.durationSeconds > 0 {
                    StubProgressDeck(
                        elapsedSeconds: state.projectedElapsed(at: Date()),
                        rawElapsedSeconds: state.elapsedSeconds,
                        durationSeconds: state.durationSeconds,
                        isPlaying: state.isPlaying,
                        updatedAt: state.updatedAt,
                        accent: accent,
                        isFullColor: true,
                        compact: true
                    )
                    .invalidatableContent()
                }

                HStack(spacing: 28) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button(intent: PlayPauseIntent()) {
                        ZStack {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.18))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.7)
                                )
                                .frame(width: 48, height: 32)

                            Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .buttonStyle(.plain)

                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(14)
        }
    }
}

private struct StubIslandArtwork: View {
    let image: UIImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    let accent: Color

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [accent.opacity(0.35), Color.white.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: max(11, size * 0.40), weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.38), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.7
                )
        )
    }
}

private struct StubPreviewBadge: View {
    let accent: Color

    var body: some View {
        Text("PREVIEW")
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(accent.opacity(0.20))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(accent.opacity(0.45), lineWidth: 0.7)
                    )
            )
            .lineLimit(1)
    }
}
#endif
