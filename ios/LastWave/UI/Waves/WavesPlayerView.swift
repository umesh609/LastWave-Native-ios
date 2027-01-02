import AVKit
import SwiftUI
import UIKit


struct WavesPlayerView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var isCanvasReady = false
    @State private var showLyrics = false
    @State private var showQueueSheet = false
    @State private var showEqualizerSheet = false
    @State private var showTagEditorSheet = false
    @State private var showShareCardSheet = false
    @State private var showListenTogetherSheet = false
    @State private var showStandBySheet = false
    @State private var seekFlashText: String?
    @State private var seekFlashIsForward = true
    @State private var seekFlashTask: Task<Void, Never>?
    @State private var playPulse = 0
    @State private var skipPulse = 0
    @State private var favoritePulse = 0
    @State private var isWideStage = false

    private static let controlsHeight: CGFloat = 330

    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }

    private var artworkPalette: WavesArtworkColors {
        WavesArtworkColors(meshColors: appModel.artworkMeshColors)
    }

    var body: some View {
        let paletteColors = artworkPalette.background(for: scheme, amoled: theme.isPureBlack)
        let canvas = appModel.playback.canvasState.current
        let canvasEnabled = appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let tallCandidate = canvas?.localTallVideoURL ?? canvas?.tallURL
        let hasTallCanvas = canvasEnabled && tallCandidate != nil
        let hasSquareCanvas = canvasEnabled && canvas != nil && !hasTallCanvas

        let fillsStage = hasTallCanvas && !isWideStage && !showLyrics

        ZStack {
            LinearGradient(colors: paletteColors, startPoint: .top, endPoint: .bottom)
                .overlay {
                    if !reduceTransparency {
                        frostedCover(url: currentTrack?.artworkUrl)
                    }
                }
                .overlay {
                    if fillsStage, let tallURL = tallCandidate {
                        tallCanvasLayer(url: tallURL, fallback: canvas?.fallbackURL ?? canvas?.videoURL, shade: paletteColors.first ?? .black)
                    }
                }
                .ignoresSafeArea(.all)

            GeometryReader { proxy in
                let isWide = sizeClass == .regular || proxy.size.width > proxy.size.height
                let top = proxy.safeAreaInsets.top
                let isBleeding = !isWide && !showLyrics && top + proxy.size.height - proxy.size.width >= Self.controlsHeight
                let fillsScreen = hasTallCanvas && !isWide && !showLyrics

                VStack(spacing: 0) {
                    topButtons
                        .zIndex(2)

                    if let track = currentTrack {
                        HStack(spacing: WavesMetrics.margin) {
                            mainColumn(
                                track: track,
                                isWide: isWide,
                                proxyWidth: proxy.size.width,
                                bleedHeight: isBleeding ? (top + 56) : nil,
                                hidesCover: fillsScreen && isCanvasReady,
                                squareCanvas: hasSquareCanvas ? canvas : nil
                            )
                            .frame(maxWidth: isWide ? min(540, proxy.size.height * 0.58) : .infinity)

                            if isWide && showLyrics {
                                LyricsView(isExpanded: true) {
                                    withAnimation(reduceMotion ? nil : .smooth) { showLyrics = false }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .transition(.opacity)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, isWide ? WavesMetrics.margin : 0)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .onChange(of: isWide, initial: true) { _, val in
                    if isWideStage != val { isWideStage = val }
                }
            }
        }
        .presentationBackground(.clear)
        .task(id: currentTrack?.id) {
            isCanvasReady = false
            guard let track = currentTrack else { return }
            await appModel.refreshArtworkColors(for: track, fallback: theme.meshColors(alpha: 0.95))
            await appModel.playback.prepareCanvasForCurrentTrackIfNeeded()
        }
        .onChange(of: appModel.playback.canvasState.isEnabled) { _, on in
            if !on { isCanvasReady = false }
        }
        .onDisappear {
            seekFlashTask?.cancel()
            seekFlashTask = nil
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    guard value.translation.height > 110, abs(value.translation.width) < 90 else { return }
                    appModel.isNowPlayingPresented = false
                }
        )
        .sheet(isPresented: $showQueueSheet) { QueueSheet() }
        .sheet(isPresented: $showEqualizerSheet) { EqualizerView() }
        .sheet(isPresented: $showTagEditorSheet) {
            if let track = currentTrack { TagEditorSheet(track: track) }
        }
        .sheet(isPresented: $showShareCardSheet) {
            if let track = currentTrack { WavesShareStudioSheet(track: track) }
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack { ListenTogetherView() }
        }
        .fullScreenCover(isPresented: $showStandBySheet) {
            StandByLyricView()
        }
        .sensoryFeedback(.impact(weight: .light), trigger: playPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.success, trigger: favoritePulse)
    }


    @ViewBuilder
    private func frostedCover(url: String?) -> some View {
        if let url, !url.isEmpty {
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height) * 1.18
                ArtworkImage(url: url, cornerRadius: 0, symbol: "music.note", size: nil)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipped()
                    .saturation(1.45)
                    .blur(radius: 46, opaque: true)
                    .overlay { (scheme == .dark ? Color.black : Color.white).opacity(WavesCoverFrost.veil) }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
                    .clipped()
            }
            .opacity(WavesCoverFrost.strength)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func tallCanvasLayer(url: URL, fallback: URL?, shade: Color) -> some View {
        CanvasVideoView(
            url: url,
            isEnabled: appModel.playback.canvasState.isEnabled,
            fallbackURL: fallback
        ) {
            withAnimation(.smooth(duration: 0.55)) { isCanvasReady = true }
        }
        .opacity(isCanvasReady ? 1 : 0)
        .overlay {
            LinearGradient(
                stops: [
                    .init(color: shade.opacity(0.45), location: 0),
                    .init(color: shade.opacity(0), location: 0.22),
                    .init(color: shade.opacity(0), location: 0.42),
                    .init(color: shade.opacity(0.90), location: 0.68),
                    .init(color: shade, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(isCanvasReady ? 1 : 0)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }


    private var topGlassVariant: GlassStyleVariant {
        let canvas = appModel.playback.canvasState.current
        let canvasEnabled = appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        return (canvasEnabled && (canvas?.localTallVideoURL ?? canvas?.tallURL) != nil && !showLyrics) ? .clear : .regular
    }

    private var topButtons: some View {
        let variant = topGlassVariant
        return RealGlassContainer(spacing: 14) {
            HStack {
                Button {
                    appModel.isNowPlayingPresented = false
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(WavesCircleStyle(isGlass: true, glassVariant: variant))
                .accessibilityLabel("Close Player")

                Spacer()

                if let track = currentTrack {
                    Menu {
                        if let _ = appModel.playback.canvasState.current {
                            Button {
                                appModel.playback.toggleCanvas()
                            } label: {
                                Label(appModel.playback.canvasState.isEnabled ? "Hide Canvas" : "Show Canvas", systemImage: "play.rectangle")
                            }
                        } else {
                            Button {
                                appModel.playback.toggleCanvas()
                            } label: {
                                Label(appModel.playback.canvasState.isEnabled ? "Canvas Enabled" : "Enable Canvas", systemImage: "play.rectangle")
                            }
                        }
                        Button { appModel.openArtist(for: track) } label: { Label("View Artist", systemImage: "person.crop.circle") }
                        Button { showEqualizerSheet = true } label: { Label("Equalizer & Effects", systemImage: "slider.vertical.3") }
                        Button { showListenTogetherSheet = true } label: { Label("Listen Together", systemImage: "person.2.wave.2") }
                        Menu("Speed") {
                            ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { opt in
                                Button {
                                    appModel.updateEffects { $0.rate = Float(opt) }
                                } label: {
                                    let active = abs(Double(appModel.playback.audioEngine.effects.rate) - opt) < 0.01
                                    if active { Label("\(opt, specifier: "%.2g")×", systemImage: "checkmark") } else { Text("\(opt, specifier: "%.2g")×") }
                                }
                            }
                        }
                        Menu("Sleep Timer") {
                            ForEach([15, 30, 45, 60], id: \.self) { mins in
                                Button("\(mins) minutes") { appModel.playback.setSleepTimer(seconds: mins * 60) }
                            }
                            Button("End of Track") { appModel.playback.setSleepTimerAtEndOfTrack() }
                            if playbackState.sleepTimerRemainingSeconds != nil || playbackState.sleepTimerEndOfTrack {
                                Button("Cancel Timer", role: .destructive) { appModel.playback.clearSleepTimer() }
                            }
                        }
                        Button { showStandBySheet = true } label: { Label("StandBy Clock & Lyrics", systemImage: "clock") }
                        Button { showShareCardSheet = true } label: { Label("Share Lyric Card", systemImage: "square.and.arrow.up") }
                        Button { showTagEditorSheet = true } label: { Label("Edit Audio Tags", systemImage: "tag") }
                        Button { appModel.downloadTrack(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .frame(width: 44, height: 44)
                            .wavesLiquidGlass(or: Color.primary.opacity(0.12), variant: variant)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More")
                }
            }
            .padding(.horizontal, WavesMetrics.margin)
            .frame(height: 56)
        }
    }


    private func mainColumn(
        track: PlayableTrack,
        isWide: Bool,
        proxyWidth: CGFloat,
        bleedHeight: CGFloat?,
        hidesCover: Bool,
        squareCanvas: CanvasArtwork?
    ) -> some View {
        let isCompact = !isWide && showLyrics

        return VStack(spacing: 0) {
            if isCompact {
                HStack(spacing: 12) {
                    coverArt(track: track, width: 64, bleedHeight: nil, hasCorners: true, squareCanvas: nil)
                    trackHeading(track: track, isCompact: true)
                }
                .padding(.horizontal, WavesMetrics.margin)

                LyricsView(isExpanded: true) {
                    withAnimation(reduceMotion ? nil : .smooth) { showLyrics = false }
                }
                .frame(maxHeight: .infinity)
                .clipped()
                .padding(.top, 8)
                .transition(.opacity)
            } else {
                VStack(spacing: 20) {
                    coverArt(
                        track: track,
                        width: bleedHeight != nil ? proxyWidth : min(max(180, proxyWidth - WavesMetrics.margin * 2), 340),
                        bleedHeight: bleedHeight,
                        hasCorners: bleedHeight == nil,
                        squareCanvas: squareCanvas
                    )
                    .opacity(hidesCover ? 0 : 1)
                    .matchedGeometryEffect(id: "playerArtwork", in: namespace)

                    trackHeading(track: track, isCompact: false)
                        .padding(.horizontal, WavesMetrics.margin)
                }
            }

            Group {
                ScrollView(.horizontal, showsIndicators: false) {
                    let rate = appModel.playback.audioEngine.effects.rate
                    let customSpeed = abs(rate - 1.0) > 0.01
                    let sleepActive = playbackState.sleepTimerEndOfTrack || playbackState.sleepTimerRemainingSeconds != nil
                    let wc = WavesColors(theme: theme)

                    HStack(spacing: 8) {
                        if appModel.canSwitchTrackMediaMode {
                            PlayerMediaModeStrip(darkSurface: false)
                        }

                        Button {
                            appModel.playback.cyclePlaybackSpeed()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "speedometer")
                                    .font(.system(size: 10, weight: .bold))
                                Text(customSpeed ? String(format: "%.2gx", rate) : "1x")
                                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                            }
                            .foregroundStyle(customSpeed ? wc.onAccent : Color.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule(style: .continuous).fill(customSpeed ? wc.accent : Color.primary.opacity(0.09)))
                            .frame(minHeight: 34)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cycle playback speed")

                        Button {
                            appModel.playback.cycleSleepTimer()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: sleepActive ? "moon.zzz.fill" : "moon.zzz")
                                    .font(.system(size: 10, weight: .bold))
                                Text(sleepBadgeText)
                                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                            }
                            .foregroundStyle(sleepActive ? wc.onAccent : Color.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule(style: .continuous).fill(sleepActive ? wc.accent : Color.primary.opacity(0.09)))
                            .frame(minHeight: 34)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cycle sleep timer")

                        Button {
                            showStandBySheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "clock")
                                    .font(.system(size: 10, weight: .bold))
                                Text("StandBy")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.09)))
                            .frame(minHeight: 34)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("StandBy clock and lyrics")
                    }
                    .padding(.vertical, 2)
                }
                Spacer(minLength: isCompact ? 6 : 10)
                    .frame(maxHeight: isCompact ? 10 : (isWide ? 28 : 44))
                WavesRippleSeekBar(
                    positionMs: playbackState.positionMs,
                    durationMs: playbackState.durationMs,
                    qualityLabel: qualityPillLabel,
                    onTapQuality: { showEqualizerSheet = true },
                    isPlaying: playbackState.isPlaying,
                    isScrubbing: $isScrubbing,
                    scrubPositionMs: $scrubPositionMs,
                    onSeek: { target in
                        Task { @MainActor in
                            await appModel.playback.seek(toMs: target)
                            isScrubbing = false
                        }
                    }
                )
                Spacer(minLength: isCompact ? 8 : 12)
                    .frame(maxHeight: isCompact ? 12 : (isWide ? 18 : 22))
                transportRow(track: track)
                Spacer(minLength: isCompact ? 6 : 10)
                    .frame(maxHeight: isCompact ? 10 : (isWide ? 16 : 20))
                bottomRow
                Spacer(minLength: 4)
                    .frame(maxHeight: isCompact ? 4 : 10)
            }
            .padding(.horizontal, WavesMetrics.margin)
        }
        .padding(.bottom, 12)
    }

    private func coverArt(
        track: PlayableTrack,
        width: CGFloat,
        bleedHeight: CGFloat?,
        hasCorners: Bool,
        squareCanvas: CanvasArtwork?
    ) -> some View {
        let side = max(64, width)
        let corner = hasCorners ? WavesMetrics.artworkRadius(for: side) : 0

        return ZStack {
            ArtworkImage(url: track.artworkUrl, cornerRadius: corner, symbol: "music.note", size: side)

            if let squareCanvas {
                CanvasVideoView(
                    url: squareCanvas.localSquareVideoURL ?? squareCanvas.videoURL,
                    isEnabled: appModel.playback.canvasState.isEnabled,
                    fallbackURL: squareCanvas.fallbackURL
                ) {
                    withAnimation(.smooth(duration: 0.45)) { isCanvasReady = true }
                }
                .opacity(isCanvasReady ? 1 : 0)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            }
        }
        .frame(width: side, height: side)
        .overlay {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { jumpSeek(-10_000, label: "-10s", forward: false) }
                    Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { jumpSeek(10_000, label: "+10s", forward: true) }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .overlay {
            if let seekFlashText, side > 100 {
                Label(seekFlashText, systemImage: seekFlashIsForward ? "goforward.10" : "gobackward.10")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.62), in: Capsule())
            }
        }
        .overlay(alignment: .top) {
            if bleedHeight != nil {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(scheme == .dark ? 0.52 : 0.24), location: 0.0),
                        .init(color: .black.opacity(scheme == .dark ? 0.20 : 0.08), location: 0.20),
                        .init(color: .clear, location: 0.36)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
        }
        .mask {
            if bleedHeight != nil {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.46),
                        .init(color: .black.opacity(0.75), location: 0.66),
                        .init(color: .black.opacity(0.28), location: 0.84),
                        .init(color: .black.opacity(0), location: 0.99),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                Rectangle()
            }
        }
        .padding(.top, bleedHeight.map { -$0 } ?? 0)
        .gesture(
            DragGesture(minimumDistance: 28)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if abs(dx) > abs(dy) * 1.3 {
                        if dx < -55 { skipPulse += 1; Task { await appModel.playback.skipNext() } }
                        else if dx > 55 { skipPulse += 1; Task { await appModel.playback.skipPrevious() } }
                    }
                }
        )
    }

    private func trackHeading(track: PlayableTrack, isCompact: Bool) -> some View {
        let isFav = appModel.isFavorite(trackId: track.id)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .wavesFont(isCompact ? .section : .title)
                        .foregroundStyle(Color.primary)
                        .lineLimit(isCompact ? 1 : 2)
                    if track.isExplicit {
                        Text("E")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                Button {
                    appModel.openArtist(for: track)
                } label: {
                    HStack(spacing: 4) {
                        Text(track.artist)
                            .font(.body)
                            .foregroundStyle(Color.primary.opacity(0.70))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.45))
                    }
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pressScaleFeedback(scale: 0.97)
                .accessibilityLabel("View artist \(track.artist)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                favoritePulse += 1
                Task { await appModel.toggleFavorite(for: track) }
            } label: {
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .background(Color.primary.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFav ? "Remove from Liked Songs" : "Like")

            Button {
                withAnimation(reduceMotion ? nil : .smooth) { showLyrics.toggle() }
            } label: {
                Image(systemName: "quote.bubble.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(showLyrics ? WavesColors(theme: theme).onAccent : Color.primary)
                    .frame(width: 44, height: 44)
                    .background(showLyrics ? WavesColors(theme: theme).accent : Color.primary.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lyrics")
            .accessibilityAddTraits(showLyrics ? .isSelected : [])
        }
    }

    private func transportRow(track: PlayableTrack) -> some View {
        HStack(spacing: 0) {
            Button {
                skipPulse += 1
                Task { await appModel.playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.primary)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Previous")

            Button {
                playPulse += 1
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.primary)
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(playbackState.isBuffering ? 0 : 1)
                    if playbackState.isBuffering { ProgressView() }
                }
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel(playbackState.isPlaying ? "Pause" : "Play")

            Button {
                skipPulse += 1
                Task { await appModel.playback.skipNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.primary)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Next")
        }
        .frame(maxWidth: 276)
        .frame(height: 64)
    }

    private var sleepBadgeText: String {
        if playbackState.sleepTimerEndOfTrack { return "End" }
        if let rem = playbackState.sleepTimerRemainingSeconds, rem > 0 {
            let mins = max(1, (rem + 59) / 60)
            return "\(mins)m"
        }
        return "Sleep"
    }

    private var bottomRow: some View {
        let shuffleOn = playbackState.queue.shuffleEnabled
        let repeatMode = playbackState.queue.repeatMode
        let repeatOn = repeatMode != .off
        let c = WavesColors(theme: theme)

        return HStack(spacing: WavesMetrics.connectedGap) {
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(shuffleOn ? c.onAccent : Color.primary)
                    .frame(width: 60, height: 52)
                    .background(shuffleOn ? c.accent : Color.primary.opacity(0.10), in: leadingShape(isOn: shuffleOn))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle")

            HStack(spacing: 0) {
                WavesAirPlayRouteButton(accent: c.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .clipped()
                Color.primary.opacity(0.14).frame(width: 1, height: 22)
                Button {
                    showQueueSheet = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Playing Queue")
            }
            .background(Color.primary.opacity(0.10), in: Capsule(style: .continuous))
            .frame(maxWidth: .infinity)
            .frame(height: 52)

            Button {
                appModel.playback.cycleRepeatMode()
            } label: {
                Image(systemName: repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(repeatOn ? c.onAccent : Color.primary)
                    .frame(width: 60, height: 52)
                    .background(repeatOn ? c.accent : Color.primary.opacity(0.10), in: trailingShape(isOn: repeatOn))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Repeat")
        }
    }

    private func leadingShape(isOn: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 26, bottomLeadingRadius: 26,
            bottomTrailingRadius: isOn ? 26 : WavesMetrics.innerRadius,
            topTrailingRadius: isOn ? 26 : WavesMetrics.innerRadius,
            style: .continuous
        )
    }

    private func trailingShape(isOn: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: isOn ? 26 : WavesMetrics.innerRadius,
            bottomLeadingRadius: isOn ? 26 : WavesMetrics.innerRadius,
            bottomTrailingRadius: 26, topTrailingRadius: 26,
            style: .continuous
        )
    }

    private var qualityPillLabel: String? {
        if let specs = playbackState.audioSpecs {
            return specs.isHiRes ? "Hi-Res · \(Int(specs.outputSampleRateHz / 1000)) kHz" : (specs.isLossless ? "Lossless FLAC" : specs.sourceName)
        }
        return playbackState.playingQualityTier?.displayName
    }

    private func jumpSeek(_ deltaMs: Int64, label: String, forward: Bool) {
        let raw = playbackState.positionMs + deltaMs
        let target = playbackState.durationMs > 0 ? max(0, min(playbackState.durationMs, raw)) : max(0, raw)
        seekFlashIsForward = forward
        withAnimation(reduceMotion ? nil : .snappy) { seekFlashText = label }
        seekFlashTask?.cancel()
        seekFlashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(750))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { seekFlashText = nil } }
        }
        Task { await appModel.playback.seek(toMs: target) }
    }
}

@MainActor
private struct WavesAirPlayRouteButton: UIViewRepresentable {
    let accent: Color

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        picker.tintColor = .label
        picker.activeTintColor = UIColor(accent)
        picker.tintAdjustmentMode = .normal
        picker.setContentHuggingPriority(.defaultHigh, for: .vertical)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = .label
        uiView.activeTintColor = UIColor(accent)
    }
}