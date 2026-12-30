import SwiftUI

struct CustomDynamicIslandOverlay: View {
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(\.lastWaveRootTopInset) private var rootTopInset
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isExpanded = false

    private var islandStore: DynamicIslandPreferencesStore {
        DynamicIslandPreferencesStore.shared
    }

    private var config: DynamicIslandConfig {
        islandStore.config
    }

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    private var albumAccent: Color {
        if config.style == .albumTint, let extracted = appModel.artworkMeshColors.first {
            return extracted
        }
        return theme.accent
    }

    private var qualityBadgeText: String? {
        if let specs = playbackState.audioSpecs {
            if specs.isHiRes {
                return "HI-RES \(Int(specs.outputSampleRateHz / 1000))k"
            }
            if specs.isLossless {
                return "LOSSLESS"
            }
            let src = specs.sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
            return src.isEmpty ? nil : src.uppercased()
        }
        if let quality = playbackState.playingQualityTier {
            return quality.displayName.components(separatedBy: " ").first?.uppercased()
        }
        return nil
    }

    private var activeLyricSnippet: String? {
        guard config.showLyricsSnippet,
              let idx = appModel.playback.lyricsState.activeLineIndex,
              let lines = appModel.playback.lyricsState.current?.lines,
              lines.indices.contains(idx) else {
            return nil
        }
        let line = lines[idx]
        if appModel.playback.lyricsState.showRomanization,
           let rom = line.romanizedText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rom.isEmpty {
            return rom
        }
        let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        if let track = currentTrack {
            let liveSize = layout.liveScreenSize
            let isPortrait = liveSize.width <= 1 || liveSize.width <= liveSize.height
            let hasHardwareIsland = rootTopInset >= 54 && isPortrait
            let topOffset: CGFloat = hasHardwareIsland ? 11 : (rootTopInset >= 40 && isPortrait ? rootTopInset + 2 : max(8, rootTopInset + 4))
            let availWidth = liveSize.width > 1 ? liveSize.width : layout.devicePreset.logicalSize.width
            let expandedWidth = min(372, max(280, availWidth - 24))
            let collapsedWidth: CGFloat = {
                if hasHardwareIsland {
                    return config.style == .compactPill ? min(214, max(190, availWidth - 168)) : min(232, max(206, availWidth - 150))
                }
                return config.style == .compactPill ? min(184, max(150, availWidth - 140)) : min(218, max(172, availWidth - 120))
            }()

            ZStack(alignment: .top) {
                if isExpanded {
                    Color.black.opacity(0.24)
                        .ignoresSafeArea()
                        .onTapGesture {
                            collapseIsland()
                        }
                        .transition(.opacity)
                }

                VStack(spacing: 0) {
                    islandContainer(
                        track: track,
                        hasHardwareIsland: hasHardwareIsland,
                        collapsedWidth: collapsedWidth,
                        expandedWidth: expandedWidth
                    )
                    .padding(.top, topOffset)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea(edges: .top)
            }
            .onChange(of: appModel.isNowPlayingPresented) { _, presented in
                if presented && isExpanded {
                    isExpanded = false
                }
            }
        }
    }

    private func islandContainer(
        track: PlayableTrack,
        hasHardwareIsland: Bool,
        collapsedWidth: CGFloat,
        expandedWidth: CGFloat
    ) -> some View {
        let isCompactStyle = config.style == .compactPill
        let cornerRadius: CGFloat = isExpanded ? (isCompactStyle ? 30 : 38) : 22
        let pillShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        return Group {
            if isExpanded {
                expandedContent(track: track, hasHardwareIsland: hasHardwareIsland)
                    .frame(width: expandedWidth)
                    .background {
                        islandBackground(cornerRadius: cornerRadius)
                    }
                    .clipShape(pillShape)
                    .overlay(pillShape.strokeBorder(borderColor, lineWidth: 1.0))
                    .shadow(color: shadowTint.opacity(0.36), radius: 24, x: 0, y: 10)
            } else {
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        isExpanded = true
                    }
                } label: {
                    collapsedContent(track: track, hasHardwareIsland: hasHardwareIsland)
                        .frame(width: collapsedWidth, height: hasHardwareIsland ? 37 : 34)
                        .background {
                            islandBackground(cornerRadius: cornerRadius)
                        }
                        .clipShape(pillShape)
                        .overlay(pillShape.strokeBorder(borderColor, lineWidth: 0.75))
                        .shadow(color: shadowTint.opacity(0.24), radius: 10, x: 0, y: 4)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Custom Dynamic Island: \(track.title) by \(track.artist)")
                .accessibilityHint("Double tap to expand controls")
            }
        }
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: isExpanded)
        .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: config.style)
    }

    @ViewBuilder
    private func islandBackground(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch config.style {
        case .albumTint:
            ZStack {
                shape.fill(Color.black)
                shape.fill(
                    LinearGradient(
                        colors: [albumAccent.opacity(isExpanded ? 0.32 : 0.24), Color.black.opacity(0.95)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        case .waveform, .minimal, .compactPill:
            shape.fill(Color.black)
        }
    }

    private var borderColor: Color {
        switch config.style {
        case .albumTint:
            return albumAccent.opacity(isExpanded ? 0.55 : 0.42)
        case .waveform:
            return playbackState.isPlaying ? theme.accent.opacity(0.32) : Color.white.opacity(0.16)
        case .minimal, .compactPill:
            return Color.white.opacity(isExpanded ? 0.18 : 0.14)
        }
    }

    private var shadowTint: Color {
        config.style == .albumTint ? albumAccent : Color.black
    }

    @ViewBuilder
    private func collapsedContent(track: PlayableTrack, hasHardwareIsland: Bool) -> some View {
        let isCompact = config.style == .compactPill
        let artSize: CGFloat = isCompact ? 22 : 24
        let artRadius: CGFloat = isCompact ? 11 : 7

        if hasHardwareIsland {
            HStack(spacing: 0) {
                ArtworkImage(url: track.artworkUrl, cornerRadius: artRadius, symbol: "music.note", size: artSize)
                    .padding(.leading, isCompact ? 7 : 8)
                Spacer(minLength: 122)
                trailingCollapsedAccessory(compact: true)
                    .padding(.trailing, isCompact ? 8 : 10)
            }
        } else {
            HStack(spacing: 8) {
                ArtworkImage(url: track.artworkUrl, cornerRadius: artRadius, symbol: "music.note", size: artSize)
                if !isCompact {
                    Text(track.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                trailingCollapsedAccessory(compact: isCompact)
            }
            .padding(.horizontal, isCompact ? 8 : 10)
        }
    }

    @ViewBuilder
    private func trailingCollapsedAccessory(compact: Bool) -> some View {
        let tint = theme.readableAccent(against: .black, minimumRatio: 3.5)
        switch config.style {
        case .waveform:
            PlayingBarsView(isAnimating: playbackState.isPlaying, color: tint, barCount: compact ? 3 : 4)
                .scaleEffect(0.82)
        case .albumTint:
            PlayingBarsView(isAnimating: playbackState.isPlaying, color: albumAccent, barCount: compact ? 3 : 4)
                .scaleEffect(0.82)
        case .minimal:
            Circle()
                .fill(playbackState.isPlaying ? tint : Color.white.opacity(0.42))
                .frame(width: 7, height: 7)
        case .compactPill:
            Image(systemName: playbackState.isPlaying ? "waveform" : "pause.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(playbackState.isPlaying ? tint : Color.white.opacity(0.75))
        }
    }

    private func expandedContent(track: PlayableTrack, hasHardwareIsland: Bool) -> some View {
        let isCompact = config.style == .compactPill
        let artSize: CGFloat = isCompact ? 44 : 52
        let topPad: CGFloat = hasHardwareIsland ? 44 : (isCompact ? 14 : 16)
        let horizontalPad: CGFloat = isCompact ? 14 : 16
        let readableAccent = theme.readableAccent(against: .black, minimumRatio: 4.5)

        return VStack(alignment: .leading, spacing: isCompact ? 10 : 12) {
            HStack(spacing: 12) {
                Button {
                    dismissAndOpenPlayer()
                } label: {
                    HStack(spacing: 12) {
                        ArtworkImage(url: track.artworkUrl, cornerRadius: isCompact ? 10 : 12, symbol: "music.note", size: artSize)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(isCompact ? .subheadline.weight(.bold) : .headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if let lyric = activeLyricSnippet {
                                Text(lyric)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(readableAccent)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(track.artist)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pressScaleFeedback(scale: 0.98)

                if config.showQualityBadge, let badge = qualityBadgeText {
                    Text(badge)
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.14)))
                        .lineLimit(1)
                }

                Button {
                    collapseIsland()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Collapse Dynamic Island")
            }

            if config.showProgressBar {
                islandProgressBar(readableAccent: readableAccent)
            }

            if config.showControls {
                islandControlsRow(track: track, readableAccent: readableAccent)
            } else {
                Button {
                    dismissAndOpenPlayer()
                } label: {
                    Label("Open Now Playing", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .pressScaleFeedback(scale: 0.97)
            }
        }
        .padding(.top, topPad)
        .padding(.horizontal, horizontalPad)
        .padding(.bottom, isCompact ? 12 : 14)
    }

    private func islandProgressBar(readableAccent: Color) -> some View {
        let duration = max(playbackState.durationMs, 1)
        let pos = min(max(playbackState.positionMs, 0), duration)
        let progress = Double(pos) / Double(duration)
        let fillTint = config.style == .albumTint ? albumAccent : readableAccent

        return VStack(spacing: 5) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.18))
                    Capsule(style: .continuous)
                        .fill(fillTint)
                        .frame(width: max(4, proxy.size.width * progress))
                }
            }
            .frame(height: 4)
            .animation(reduceMotion ? nil : .linear(duration: 0.25), value: pos)

            HStack {
                Text(formatTime(pos))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                Text(formatTime(duration))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.65))
            }
        }
    }

    private func islandControlsRow(track: PlayableTrack, readableAccent: Color) -> some View {
        let isFav = appModel.isFavorite(trackId: track.id)
        return HStack {
            Button {
                Task { @MainActor in await appModel.toggleFavorite(for: track) }
            } label: {
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isFav ? readableAccent : Color.white.opacity(0.85))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel(isFav ? "Remove from Favorites" : "Add to Favorites")

            Spacer()

            Button {
                Task { @MainActor in await appModel.playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Previous Track")

            Spacer()

            Button {
                Task { @MainActor in await appModel.playback.togglePlayPause() }
            } label: {
                Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel(playbackState.isPlaying ? "Pause" : "Play")

            Spacer()

            Button {
                Task { @MainActor in await appModel.playback.skipNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Next Track")

            Spacer()

            Button {
                dismissAndOpenPlayer()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Open Now Playing")
        }
    }

    private func collapseIsland() {
        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
            isExpanded = false
        }
    }

    private func dismissAndOpenPlayer() {
        isExpanded = false
        appModel.isNowPlayingPresented = true
    }
}