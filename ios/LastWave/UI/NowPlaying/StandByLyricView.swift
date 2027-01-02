import ImageIO
import SwiftUI
import UIKit

struct StandByLyricView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var artworkImage: UIImage?
    @State private var previousIdleDisabled = false

    private var accent: Color {
        theme.readableAccent(against: Color(hex: 0x050508), minimumRatio: 5.5)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let now = context.date
            let live = LivePlaybackStateStore.shared.load()
            let playbackState = appModel.playback.state
            let activeTrack = playbackState.currentTrack
            let title = activeTrack?.title ?? live.trackTitle
            let artist = activeTrack?.artist ?? live.artist
            let isPlaying = activeTrack != nil ? playbackState.isPlaying : live.isPlaying
            let durationSec = activeTrack != nil
                ? Double(max(0, playbackState.durationMs)) / 1000.0
                : live.durationSeconds
            let elapsedSec: Double = {
                if activeTrack != nil {
                    return Double(max(0, playbackState.positionMs)) / 1000.0
                }
                return live.projectedElapsed(at: now)
            }()
            let progress = durationSec > 0 ? min(1.0, max(0.0, elapsedSec / durationSec)) : 0.0
            let artKey = activeTrack?.artworkUrl ?? live.albumArtPath ?? "standby-none"

            ZStack {
                Color.black
                    .ignoresSafeArea(.all)

                RadialGradient(
                    colors: [accent.opacity(0.24), Color.clear],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 520
                )
                .ignoresSafeArea(.all)

                GeometryReader { geo in
                    let isLandscape = geo.size.width > geo.size.height

                    ZStack(alignment: .topTrailing) {
                        if isLandscape {
                            HStack(spacing: 28) {
                                clockAndDeckColumn(
                                    now: now,
                                    title: title,
                                    artist: artist,
                                    isPlaying: isPlaying,
                                    elapsedSec: elapsedSec,
                                    durationSec: durationSec,
                                    progress: progress,
                                    live: live,
                                    compact: geo.size.height < 420
                                )
                                .frame(width: max(220, geo.size.width * 0.42))

                                lyricsSpotlightColumn(isLandscape: true)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .padding(.horizontal, 26)
                            .padding(.vertical, 20)
                            .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            VStack(spacing: 20) {
                                clockAndDeckColumn(
                                    now: now,
                                    title: title,
                                    artist: artist,
                                    isPlaying: isPlaying,
                                    elapsedSec: elapsedSec,
                                    durationSec: durationSec,
                                    progress: progress,
                                    live: live,
                                    compact: geo.size.height < 700
                                )

                                lyricsSpotlightColumn(isLandscape: false)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .padding(.horizontal, 22)
                            .padding(.vertical, 24)
                            .frame(width: geo.size.width, height: geo.size.height)
                        }

                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.14), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.7))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                        .padding(.trailing, 14)
                        .accessibilityLabel("Exit StandBy mode")
                    }
                }
            }
            .task(id: artKey) {
                artworkImage = await loadArtwork(
                    urlString: activeTrack?.artworkUrl,
                    localPath: live.albumArtPath
                )
            }
        }
        .preferredColorScheme(.dark)
        .presentationBackground(Color.black)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            previousIdleDisabled = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = previousIdleDisabled
        }
    }

    private func clockAndDeckColumn(
        now: Date,
        title: String,
        artist: String,
        isPlaying: Bool,
        elapsedSec: Double,
        durationSec: Double,
        progress: Double,
        live: LivePlaybackState,
        compact: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(now.formatted(.dateTime.hour().minute()))
                    .font(.system(size: compact ? 54 : 68, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                Text(now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Group {
                    if let artworkImage {
                        Image(uiImage: artworkImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            Color.white.opacity(0.10)
                            Image(systemName: "music.note")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(accent)
                        }
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.7)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(artist)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
            }

            VStack(spacing: 5) {
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.16))
                        Capsule(style: .continuous)
                            .fill(accent)
                            .frame(width: max(4, barGeo.size.width * CGFloat(progress)))
                    }
                }
                .frame(height: 5)

                HStack {
                    Text(formatTime(elapsedSec))
                    Spacer()
                    Text(durationSec > 0 ? "-\(formatTime(max(0, durationSec - elapsedSec)))" : "--:--")
                }
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.62))
            }

            HStack(spacing: 14) {
                Button {
                    Task { @MainActor in await appModel.playback.skipPrevious() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous track")

                Button {
                    Task { @MainActor in await appModel.playback.togglePlayPause() }
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 50, height: 50)
                        .background(accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")

                Button {
                    Task { @MainActor in await appModel.playback.skipNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next track")

                Spacer(minLength: 4)

                Button {
                    appModel.playback.cyclePlaybackSpeed()
                } label: {
                    Text(speedLabel(Float(live.playbackSpeed ?? Double(appModel.playback.audioEngine.effects.rate))))
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                        .background(Color.white.opacity(0.12), in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cycle playback speed")

                Button {
                    appModel.playback.cycleSleepTimer()
                } label: {
                    Image(systemName: sleepActive(live: live) ? "moon.zzz.fill" : "moon.zzz")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(sleepActive(live: live) ? accent : .white.opacity(0.84))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cycle sleep timer")
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                )
        )
    }

    private func lyricsSpotlightColumn(isLandscape: Bool) -> some View {
        let lyricsState = appModel.playback.lyricsState
        let lines = lyricsState.current?.lines ?? []
        let activeIdx = lyricsState.activeLineIndex

        return VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)

            if lines.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(accent.opacity(0.85))
                    Text("No Synced Lyrics")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white.opacity(0.88))
                    Text("Synced lyrics appear here line-by-line during StandBy playback.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.55))
                }
            } else {
                let currentIndex = max(0, min(activeIdx ?? 0, lines.count - 1))
                let prevLine = currentIndex > 0 ? lines[currentIndex - 1] : nil
                let activeLine = lines[currentIndex]
                let nextLine = currentIndex + 1 < lines.count ? lines[currentIndex + 1] : nil
                let nextLine2 = currentIndex + 2 < lines.count ? lines[currentIndex + 2] : nil

                VStack(alignment: .leading, spacing: isLandscape ? 14 : 16) {
                    if let prevLine {
                        Text(prevLine.text)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.36))
                            .lineLimit(2)
                    }

                    Button {
                        Task { @MainActor in await appModel.playback.seek(toMs: activeLine.startMs) }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(activeLine.text)
                                .font(.system(size: isLandscape ? 30 : 28, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: accent.opacity(0.45), radius: 14)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)

                            if let sub = activeLine.translatedText ?? (lyricsState.showRomanization ? activeLine.romanizedText : nil),
                               !sub.isEmpty {
                                Text(sub)
                                    .font(.headline.weight(.medium))
                                    .foregroundStyle(accent.opacity(0.92))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if let nextLine {
                        Text(nextLine.text)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.48))
                            .lineLimit(2)
                    }

                    if let nextLine2 {
                        Text(nextLine2.text)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white.opacity(0.28))
                            .lineLimit(2)
                    }
                }
                .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: currentIndex)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    private func sleepActive(live: LivePlaybackState) -> Bool {
        if appModel.playback.state.sleepTimerEndOfTrack || appModel.playback.state.sleepTimerRemainingSeconds != nil {
            return true
        }
        if live.sleepAtEndOfTrack == true { return true }
        if let end = live.sleepEndDate, end > Date() { return true }
        return false
    }

    private func speedLabel(_ rate: Float) -> String {
        if abs(rate - 1.0) <= 0.01 { return "1x" }
        if abs(rate - rate.rounded()) < 0.01 { return "\(Int(rate.rounded()))x" }
        return String(format: "%.2gx", rate)
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.towardZero)))
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%d:%02d", mins, secs)
    }

    @MainActor
    private func loadArtwork(urlString: String?, localPath: String?) async -> UIImage? {
        if let localPath, !localPath.isEmpty {
            let url = localPath.hasPrefix("file://")
                ? (URL(string: localPath) ?? URL(fileURLWithPath: localPath))
                : URL(fileURLWithPath: localPath)
            if FileManager.default.fileExists(atPath: url.path),
               let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
               let cgImage = CGImageSourceCreateThumbnailAtIndex(
                   source,
                   0,
                   [
                       kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 220,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCache: false
                   ] as CFDictionary
               ) {
                return UIImage(cgImage: cgImage)
            }
        }
        if let urlString, let url = URL(string: urlString) {
            return await ArtworkImageCache.shared.load(url)
        }
        return nil
    }
}
