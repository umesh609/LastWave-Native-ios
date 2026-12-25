import AVKit
import SwiftUI
import UIKit

// MARK: - Wave Signature Now Playing View

struct ClashPlayerView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var showLyrics = false
    @State private var showQueueSheet = false
    @State private var showEqualizerSheet = false
    @State private var showTagEditorSheet = false
    @State private var showShareCardSheet = false
    @State private var showListenTogetherSheet = false
    @State private var seekFlashText: String?
    @State private var seekFlashIsForward = true
    @State private var seekFlashTask: Task<Void, Never>?
    @State private var playTogglePulse = 0
    @State private var skipPulse = 0
    @State private var favoritePulse = 0
    @State private var canvasPulse = 0

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    private var stageAccent: Color {
        theme.readableAccent(against: Color(hex: 0x141416))
    }

    var body: some View {
        GeometryReader { geo in
            let isSplit = geo.size.width > geo.size.height && (layout.metrics.isTablet || geo.size.width >= 540)
            let isCompact = geo.size.height < 600

            ZStack {
                stageBackground(isSplit: isSplit)

                if isSplit {
                    splitLayout(size: geo.size, compact: isCompact)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    portraitLayout(size: geo.size.width, height: geo.size.height, compact: isCompact)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(.white)
        .task(id: currentTrack?.id) {
            guard let track = currentTrack else { return }
            let fallback = theme.meshColors(alpha: 0.95)
            await appModel.refreshArtworkColors(for: track, fallback: fallback)
            await appModel.playback.prepareCanvasForCurrentTrackIfNeeded()
        }
        .onDisappear {
            seekFlashTask?.cancel()
            seekFlashTask = nil
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    guard value.translation.height > 110,
                          abs(value.translation.width) < 90 else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.isNowPlayingPresented = false
                    }
                }
        )
        .sheet(isPresented: $showQueueSheet) {
            QueueSheet()
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
        }
        .sheet(isPresented: $showTagEditorSheet) {
            if let track = currentTrack {
                TagEditorSheet(track: track)
            }
        }
        .sheet(isPresented: $showShareCardSheet) {
            if let track = currentTrack {
                ShareLyricCardSheet(track: track)
            }
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack {
                ListenTogetherView()
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playTogglePulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.9), trigger: favoritePulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }

    // MARK: Stage Backdrop

    @ViewBuilder
    private func stageBackground(isSplit: Bool) -> some View {
        ZStack {
            NowPlayingBackdrop(
                artworkUrl: currentTrack?.artworkUrl,
                meshColors: appModel.artworkMeshColors.isEmpty
                    ? theme.meshColors(alpha: 0.95)
                    : appModel.artworkMeshColors,
                transitionKey: currentTrack?.id ?? "clash-np"
            )
            if isSplit {
                LinearGradient(
                    colors: [.black.opacity(0.06), .black.opacity(0.36)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .ignoresSafeArea()
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: currentTrack?.id)
    }

    // MARK: Layouts

    private func portraitLayout(size width: CGFloat, height: CGFloat, compact: Bool) -> some View {
        let widthBound = max(140, width - (layout.metrics.screenPadding * 2 + 12))
        let heightFraction: CGFloat = compact ? 0.34 : 0.41
        let artMax = min(layout.metrics.heroArtworkSize * (compact ? 1.05 : 1.24), min(widthBound, height * heightFraction))
        let accent = stageAccent

        return VStack(spacing: compact ? 8 : 12) {
            topBar

            Group {
                if showLyrics {
                    lyricsPanel(compact: compact)
                } else {
                    meltingCover(maxDimension: max(150, artMax))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: compact ? 8 : 12) {
                trackHeading(compact: compact)
                badgesRow
                    .padding(.horizontal, layout.metrics.screenPadding)
                WaveSeekBar(
                    positionMs: playbackState.positionMs,
                    durationMs: playbackState.durationMs,
                    accent: accent,
                    onSeek: { target in
                        Task { @MainActor in
                            await appModel.playback.seek(toMs: target)
                            isScrubbing = false
                        }
                    },
                    isScrubbing: $isScrubbing,
                    scrubPositionMs: $scrubPositionMs,
                    isPlaying: playbackState.isPlaying
                )
                .padding(.horizontal, layout.metrics.screenPadding)

                transportRow(compact: compact, accent: accent)
                    .padding(.horizontal, max(layout.metrics.screenPadding - 6, 10))
                bottomDeckBar(accent: accent)
                    .padding(.horizontal, layout.metrics.screenPadding)
            }
            .frame(maxWidth: layout.metrics.isTablet ? 560 : .infinity)
        }
        .padding(.top, 4)
        .padding(.bottom, compact ? 6 : 12)
    }

    private func splitLayout(size: CGSize, compact: Bool) -> some View {
        let leftWidth = min(max(240, size.width * (layout.metrics.isTablet ? 0.44 : 0.42)), layout.metrics.isTablet ? 460 : 360)
        let artMax = max(140, min(layout.metrics.heroArtworkSize * 1.15, min(leftWidth - 24, size.height - 150)))
        let accent = stageAccent

        return VStack(spacing: compact ? 4 : 8) {
            topBar

            HStack(spacing: compact ? 18 : 28) {
                VStack {
                    if showLyrics {
                        lyricsPanel(compact: true)
                    } else {
                        meltingCover(maxDimension: artMax)
                    }
                }
                .frame(width: leftWidth)
                .frame(maxHeight: .infinity)

                VStack(spacing: compact ? 8 : 12) {
                    Spacer(minLength: 0)
                    trackHeading(compact: compact)
                    badgesRow
                    WaveSeekBar(
                        positionMs: playbackState.positionMs,
                        durationMs: playbackState.durationMs,
                        accent: accent,
                        onSeek: { target in
                            Task { @MainActor in
                                await appModel.playback.seek(toMs: target)
                                isScrubbing = false
                            }
                        },
                        isScrubbing: $isScrubbing,
                        scrubPositionMs: $scrubPositionMs,
                        isPlaying: playbackState.isPlaying
                    )
                    transportRow(compact: compact, accent: accent)
                    bottomDeckBar(accent: accent)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: layout.metrics.isTablet ? 440 : 400, maxHeight: .infinity)
            }
            .padding(.horizontal, max(layout.metrics.screenPadding, 16))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 4)
        .padding(.bottom, compact ? 6 : 12)
    }

    // MARK: Top Bar

    private var topBar: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    appModel.isNowPlayingPresented = false
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Collapse player")

            Spacer(minLength: 4)

            VStack(spacing: 2) {
                Text("NOW PLAYING")
                    .waveFont(.badge)
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.70))
                Text(playbackState.queue.sourceLabel)
                    .waveFont(.rowSubtitle)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            ClashAirPlayRouteButton(tintColor: .white, activeTintColor: UIColor(stageAccent))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .accessibilityLabel("AirPlay output")

            Menu {
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) { showLyrics.toggle() }
                } label: {
                    Label(showLyrics ? "Show Artwork" : "Show Synced Lyrics", systemImage: "quote.bubble")
                }
                Button {
                    showEqualizerSheet = true
                } label: {
                    Label("Audio Studio & EQ", systemImage: "slider.vertical.3")
                }
                Button {
                    showQueueSheet = true
                } label: {
                    Label("Playing Queue", systemImage: "list.bullet")
                }
                Button {
                    showListenTogetherSheet = true
                } label: {
                    Label("Listen Together", systemImage: "person.2.wave.2")
                }
                if currentTrack != nil {
                    Button {
                        showShareCardSheet = true
                    } label: {
                        Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showTagEditorSheet = true
                    } label: {
                        Label("Edit Audio Tags", systemImage: "tag")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More player options")
        }
        .padding(.horizontal, layout.metrics.screenPadding)
    }

    // MARK: Melting Cover & Lyrics

    private func meltingCover(maxDimension: CGFloat) -> some View {
        let side = max(140, maxDimension)
        let corner = WaveMetrics.artworkRadius(for: side)
        let canvasActive = appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil

        return ZStack {
            Group {
                if canvasActive, let canvas = appModel.playback.canvasState.current {
                    CanvasVideoView(url: canvas.videoURL, isEnabled: true)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                        .transition(.opacity)
                } else {
                    ArtworkImage(url: currentTrack?.artworkUrl, cornerRadius: corner, symbol: "music.note", size: side)
                        .transition(.opacity)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.9)
            )
            .shadow(color: .black.opacity(0.45), radius: 28, x: 0, y: 16)
            .shadow(color: stageAccent.opacity(playbackState.isPlaying ? 0.28 : 0.10), radius: 34, x: 0, y: 10)
            .scaleEffect((playbackState.isPlaying && !reduceMotion) ? 1.015 : 0.96)
            .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: playbackState.isPlaying)
            .matchedGeometryEffect(id: "playerArtwork", in: namespace)
            .overlay {
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { jumpSeek(deltaMs: -10_000, label: "-10s", forward: false) }
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { jumpSeek(deltaMs: 10_000, label: "+10s", forward: true) }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .overlay {
                if let seekFlashText {
                    Label(seekFlashText, systemImage: seekFlashIsForward ? "goforward.10" : "gobackward.10")
                        .font(.system(.title3, design: .rounded).weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.65)))
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .gesture(
                DragGesture(minimumDistance: 28)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if abs(dx) > abs(dy) * 1.3 {
                            if dx < -55 {
                                skipPulse += 1
                                Task { await appModel.playback.skipNext() }
                            } else if dx > 55 {
                                skipPulse += 1
                                Task { await appModel.playback.skipPrevious() }
                            }
                        }
                    }
            )
        }
        .frame(width: side, height: side)
    }

    private func lyricsPanel(compact: Bool) -> some View {
        LyricsView(isExpanded: true) {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                showLyrics = false
            }
        }
        .padding(.horizontal, layout.metrics.screenPadding)
        .padding(.vertical, compact ? 4 : 8)
    }

    private func jumpSeek(deltaMs: Int64, label: String, forward: Bool) {
        let raw = playbackState.positionMs + deltaMs
        let target = playbackState.durationMs > 0 ? max(0, min(playbackState.durationMs, raw)) : max(0, raw)
        seekFlashIsForward = forward
        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) { seekFlashText = label }
        seekFlashTask?.cancel()
        seekFlashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(750))
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.2)) { seekFlashText = nil }
            }
        }
        Task { await appModel.playback.seek(toMs: target) }
    }

    // MARK: Track Heading & Badges

    private func trackHeading(compact: Bool) -> some View {
        let isFav = currentTrack.map { appModel.isFavorite(trackId: $0.id) } ?? playbackState.isFavorite
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(currentTrack?.title ?? "Not Playing")
                    .font(.system(compact ? .title3 : .title2, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    if currentTrack?.isExplicit == true {
                        Text("E")
                            .waveFont(.badge)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.85)))
                    }
                    Text(currentTrack?.artist ?? "Choose a track")
                        .font(.system(compact ? .subheadline : .body, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                favoritePulse += 1
                if let track = currentTrack {
                    Task { await appModel.toggleFavorite(for: track) }
                } else {
                    Task { await appModel.playback.toggleFavoriteCurrent() }
                }
            } label: {
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(isFav ? Color.pink : .white)
                    .symbolEffect(.bounce, value: reduceMotion ? false : isFav)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(isFav ? 0.22 : 0.12)))
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel(isFav ? "Remove from Favorites" : "Add to Favorites")
        }
        .padding(.horizontal, layout.metrics.screenPadding)
    }

    private var badgesRow: some View {
        let canvasOn = appModel.playback.canvasState.isEnabled
        let hapticsOn = appModel.playback.hapticsEngine.state.config.enabled
        let currentRate = Double(appModel.playback.audioEngine.effects.rate)
        let speedModified = abs(currentRate - 1.0) > 0.01

        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if currentTrack != nil {
                    Button {
                        canvasPulse += 1
                        appModel.playback.toggleCanvas()
                    } label: {
                        pillBadge(canvasOn ? "Canvas On" : "Canvas", symbol: canvasOn ? "play.rectangle.fill" : "play.rectangle", active: canvasOn)
                    }
                    .pressScaleFeedback(scale: 0.94)
                }

                Button {
                    Task { await appModel.toggleMusicHaptics() }
                } label: {
                    pillBadge("Haptics", symbol: "waveform.path.ecg", active: hapticsOn)
                }
                .pressScaleFeedback(scale: 0.94)

                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { option in
                        Button {
                            appModel.updateEffects { $0.rate = Float(option) }
                        } label: {
                            if abs(currentRate - option) < 0.01 {
                                Label(option == 1.0 ? "1×" : String(format: "%.2g×", option), systemImage: "checkmark")
                            } else {
                                Text(option == 1.0 ? "1×" : String(format: "%.2g×", option))
                            }
                        }
                    }
                } label: {
                    pillBadge(speedModified ? String(format: "%.2g×", currentRate) : "1×", symbol: "speedometer", active: speedModified)
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(AudioQualityTier.allCases, id: \.self) { tier in
                        Button {
                            appModel.setPreferredQuality(tier)
                        } label: {
                            if appModel.playback.preferredQuality == tier {
                                Label(tier.displayName, systemImage: "checkmark")
                            } else {
                                Text(tier.displayName)
                            }
                        }
                    }
                } label: {
                    pillBadge(shortQuality(playbackState.playingQualityTier ?? appModel.playback.preferredQuality), symbol: "hifispeaker", active: true)
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach([15, 30, 45, 60], id: \.self) { mins in
                        Button("\(mins) minutes") { appModel.playback.setSleepTimer(seconds: mins * 60) }
                    }
                    Button("End of Current Track") { appModel.playback.setSleepTimerAtEndOfTrack() }
                    if playbackState.sleepTimerRemainingSeconds != nil || playbackState.sleepTimerEndOfTrack {
                        Button("Turn Off Sleep Timer", role: .destructive) { appModel.playback.clearSleepTimer() }
                    }
                } label: {
                    let sleepActive = playbackState.sleepTimerRemainingSeconds != nil || playbackState.sleepTimerEndOfTrack
                    pillBadge(sleepActive ? "Timer On" : "Sleep", symbol: "timer", active: sleepActive)
                }
                .buttonStyle(.plain)
            }
        }
        .scrollIndicators(.hidden)
    }

    private func pillBadge(_ title: String, symbol: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
            Text(title)
                .waveFont(.badge)
        }
        .foregroundStyle(active ? stageAccent : .white.opacity(0.9))
        .padding(.horizontal, 11)
        .frame(minHeight: 34)
        .background(Capsule().fill(active ? stageAccent.opacity(0.22) : Color.white.opacity(0.12)))
        .overlay(Capsule().strokeBorder((active ? stageAccent : Color.white).opacity(0.24), lineWidth: 0.7))
    }

    private func shortQuality(_ tier: AudioQualityTier) -> String {
        switch tier {
        case .youtube: return "YT"
        case .dataSaver: return "96K"
        case .mp3_320: return "320K"
        case .cdLossless: return "CD"
        case .hiRes96: return "24/96"
        case .maxHiRes192: return "192K"
        case .dolbyAtmos: return "ATMOS"
        }
    }

    // MARK: Transport & Bottom Bar

    private func transportRow(compact: Bool, accent: Color) -> some View {
        let playSide: CGFloat = compact ? 62 : 70
        let fg = accent.contrastingForeground

        return HStack(spacing: 0) {
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Image(systemName: playbackState.queue.shuffleEnabled ? "shuffle.circle.fill" : "shuffle")
                    .font(.title3)
                    .foregroundStyle(playbackState.queue.shuffleEnabled ? accent : .white.opacity(0.76))
                    .frame(width: 44, height: 44)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Shuffle")

            Spacer(minLength: 4)

            Button {
                skipPulse += 1
                Task { await appModel.playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(compact ? .title2 : .title)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .pressScaleFeedback(scale: 0.88)
            .accessibilityLabel("Previous Track")

            Spacer(minLength: 4)

            Button {
                playTogglePulse += 1
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: compact ? 24 : 28, weight: .bold))
                        .foregroundStyle(fg)
                        .offset(x: playbackState.isPlaying ? 0 : 2)
                        .opacity(playbackState.isBuffering ? 0.22 : 1.0)
                    if playbackState.isBuffering {
                        ProgressView()
                            .tint(fg)
                    }
                }
                .frame(width: playSide, height: playSide)
                .background(RoundedRectangle(cornerRadius: playbackState.isPlaying ? 24 : playSide / 2, style: .continuous).fill(accent))
                .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: playbackState.isPlaying)
                .shadow(color: accent.opacity(playbackState.isPlaying ? 0.42 : 0.22), radius: 18, x: 0, y: 8)
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel(playbackState.isPlaying ? "Pause" : "Play")

            Spacer(minLength: 4)

            Button {
                skipPulse += 1
                Task { await appModel.playback.skipNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(compact ? .title2 : .title)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .pressScaleFeedback(scale: 0.88)
            .accessibilityLabel("Next Track")

            Spacer(minLength: 4)

            Button {
                appModel.playback.cycleRepeatMode()
            } label: {
                Image(systemName: repeatIcon)
                    .font(.title3)
                    .foregroundStyle(playbackState.queue.repeatMode != .off ? accent : .white.opacity(0.76))
                    .frame(width: 44, height: 44)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Repeat")
        }
    }

    private var repeatIcon: String {
        switch playbackState.queue.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat.circle.fill"
        case .one: return "repeat.1.circle.fill"
        }
    }

    private func bottomDeckBar(accent: Color) -> some View {
        let queueCount = playbackState.queue.items.count
        return HStack(spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    showLyrics.toggle()
                }
            } label: {
                Label("Lyrics", systemImage: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .waveFont(.chipLabel)
                    .foregroundStyle(showLyrics ? accent : .white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background((showLyrics ? accent : Color.white).opacity(showLyrics ? 0.24 : 0.14), in: Capsule())
            }
            .pressScaleFeedback(scale: 0.94)

            Button {
                showEqualizerSheet = true
            } label: {
                Label("EQ", systemImage: "slider.vertical.3")
                    .waveFont(.chipLabel)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Color.white.opacity(0.14), in: Capsule())
            }
            .pressScaleFeedback(scale: 0.94)

            Button {
                showQueueSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet")
                    Text(queueCount > 1 ? "Queue · \(queueCount)" : "Queue")
                        .monospacedDigit()
                }
                .waveFont(.chipLabel)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Color.white.opacity(0.14), in: Capsule())
            }
            .pressScaleFeedback(scale: 0.94)
        }
        .frame(maxWidth: .infinity)
    }
}

@MainActor
private struct ClashAirPlayRouteButton: UIViewRepresentable {
    var tintColor: UIColor
    var activeTintColor: UIColor

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        picker.tintAdjustmentMode = .normal
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
        uiView.tintAdjustmentMode = .normal
    }
}