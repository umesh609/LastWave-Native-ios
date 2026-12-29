import AVKit
import SwiftUI
import UIKit

// MARK: - Kavsoft Flagship Expandable Liquid Glass Player

struct KavsoftPlayerView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var kavDeckNS
    @Namespace private var kavSheetNS

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var isCanvasReady = false
    @State private var showLyrics = false
    @State private var isUtilityExpanded = false
    @State private var dismissDragY: CGFloat = 0
    @State private var showQueueSheet = false
    @State private var showEqualizerSheet = false
    @State private var showTagEditorSheet = false
    @State private var showShareCardSheet = false
    @State private var showListenTogetherSheet = false
    @State private var seekFlashText: String?
    @State private var seekFlashForward = true
    @State private var seekFlashTask: Task<Void, Never>?
    @State private var playPulse = 0
    @State private var skipPulse = 0
    @State private var favPulse = 0
    @State private var canvasPulse = 0

    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }
    private var stageAccent: Color { theme.readableAccent(against: Color(hex: 0x141416)) }

    private var glassVariant: GlassStyleVariant {
        let canvas = appModel.playback.canvasState.current
        let active = appModel.playback.canvasState.isEnabled && canvas != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        return active ? .clear : .regular
    }

    var body: some View {
        let canvas = appModel.playback.canvasState.current
        let canvasOn = appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let tallCandidate = canvas?.localTallVideoURL ?? canvas?.tallURL

        GeometryReader { geo in
            let isSplit = geo.size.width > geo.size.height && (sizeClass == .regular || geo.size.width >= 540)
            let isCompact = geo.size.height < 640
            let showTallBackdrop = canvasOn && !isSplit && !showLyrics && tallCandidate != nil
            let dragProgress = min(max(dismissDragY / 260, 0), 1)
            let dragCorner: CGFloat = dismissDragY > 0 ? min(42, dismissDragY * 0.25) : 0
            let dragScale: CGFloat = reduceMotion ? 1.0 : (dismissDragY > 0 ? max(0.91, 1.0 - dragProgress * 0.07) : 1.0)

            ZStack {
                NowPlayingBackdrop(
                    artworkUrl: currentTrack?.artworkUrl,
                    meshColors: appModel.artworkMeshColors.isEmpty
                        ? theme.meshColors(alpha: 0.95)
                        : appModel.artworkMeshColors,
                    transitionKey: currentTrack?.id ?? "kav-np"
                )

                if showTallBackdrop, let tallURL = tallCandidate {
                    CanvasVideoView(
                        url: tallURL,
                        isEnabled: canvasOn,
                        fallbackURL: canvas?.fallbackURL ?? canvas?.videoURL
                    ) {
                        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.38)) {
                            isCanvasReady = true
                        }
                    }
                    .opacity(isCanvasReady ? 1 : 0)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.45), location: 0),
                                .init(color: .black.opacity(0.08), location: 0.32),
                                .init(color: .black.opacity(0.55), location: 0.66),
                                .init(color: .black.opacity(0.94), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                } else if isSplit {
                    LinearGradient(
                        colors: [.black.opacity(0.08), .black.opacity(0.36)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .ignoresSafeArea()
                }

                if isSplit {
                    splitBody(size: geo.size, compact: isCompact, suppressSquareCanvas: showTallBackdrop)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    portraitBody(size: geo.size, compact: isCompact, suppressSquareCanvas: showTallBackdrop)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: dragCorner, style: .continuous))
            .scaleEffect(dragScale)
            .offset(y: dismissDragY > 0 ? dismissDragY * 0.85 : 0)
            .opacity(1.0 - Double(dragProgress) * 0.14)
            .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: dismissDragY == 0)
        }
        .foregroundStyle(.white)
        .task(id: currentTrack?.id) {
            isCanvasReady = false
            guard let track = currentTrack else { return }
            await appModel.refreshArtworkColors(for: track, fallback: theme.meshColors(alpha: 0.95))
            await appModel.playback.prepareCanvasForCurrentTrackIfNeeded()
        }
        .onChange(of: canvasOn) { _, active in
            if !active { isCanvasReady = false }
        }
        .onDisappear {
            seekFlashTask?.cancel()
            seekFlashTask = nil
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    guard !isScrubbing,
                          value.translation.height > 0,
                          abs(value.translation.height) > abs(value.translation.width) * 1.15 else { return }
                    dismissDragY = value.translation.height
                }
                .onEnded { value in
                    let dy = value.translation.height
                    let predictedY = value.predictedEndTranslation.height
                    let isVertical = abs(dy) > abs(value.translation.width) * 1.15
                    guard !isScrubbing, isVertical, (dy > 110 || predictedY > 240) else {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) { dismissDragY = 0 }
                        return
                    }
                    dismissDragY = 0
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.isNowPlayingPresented = false
                    }
                }
        )
        .sheet(isPresented: $showQueueSheet) {
            QueueSheet()
                .zoomSheetPresentation(sourceID: "kavQueue", in: kavSheetNS)
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
                .zoomSheetPresentation(sourceID: "kavStudio", in: kavSheetNS)
        }
        .sheet(isPresented: $showTagEditorSheet) {
            if let track = currentTrack {
                TagEditorSheet(track: track)
                    .zoomSheetPresentation(sourceID: "kavTags", in: kavSheetNS)
            }
        }
        .sheet(isPresented: $showShareCardSheet) {
            if let track = currentTrack {
                ShareLyricCardSheet(track: track)
                    .zoomSheetPresentation(sourceID: "kavShare", in: kavSheetNS)
            }
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack {
                ListenTogetherView()
            }
            .zoomSheetPresentation(sourceID: "kavJam", in: kavSheetNS)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.9), trigger: favPulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }

    private func portraitBody(size: CGSize, compact: Bool, suppressSquareCanvas: Bool) -> some View {
        let widthBound = max(140, size.width - (layout.metrics.screenPadding * 2 + 16))
        let artMax = min(layout.metrics.heroArtworkSize * (compact ? 1.04 : 1.18), min(widthBound, size.height * (compact ? 0.32 : 0.39)))
        let accent = stageAccent

        return VStack(spacing: compact ? 8 : 12) {
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.36))
                .frame(width: 40, height: 4.5)
                .padding(.top, 6)
                .accessibilityHidden(true)

            topBar

            Group {
                if showLyrics {
                    lyricsCardStage(compact: compact)
                } else {
                    artworkHero(side: max(150, artMax), allowCanvas: !suppressSquareCanvas)
                        .opacity((suppressSquareCanvas && isCanvasReady) ? 0.0 : 1.0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: compact ? 8 : 12) {
                titleRow(compact: compact)
                scrubberRow(accent: accent)
                    .padding(.horizontal, layout.metrics.screenPadding)
                transportRow(compact: compact, accent: accent)
                    .padding(.horizontal, max(layout.metrics.screenPadding - 6, 10))
                expandableUtilityDeck(accent: accent)
                    .padding(.horizontal, layout.metrics.screenPadding)
            }
            .frame(maxWidth: layout.metrics.isTablet ? 560 : .infinity)
        }
        .padding(.bottom, compact ? 6 : 14)
    }

    private func splitBody(size: CGSize, compact: Bool, suppressSquareCanvas: Bool) -> some View {
        let leftWidth = min(max(240, size.width * (layout.metrics.isTablet ? 0.44 : 0.42)), layout.metrics.isTablet ? 460 : 360)
        let artMax = max(140, min(layout.metrics.heroArtworkSize * 1.12, min(leftWidth - 24, size.height - 150)))
        let accent = stageAccent

        return VStack(spacing: 6) {
            topBar

            HStack(spacing: compact ? 18 : 28) {
                VStack(spacing: 8) {
                    if showLyrics {
                        lyricsCardStage(compact: true)
                            .frame(maxHeight: .infinity)
                    } else {
                        artworkHero(side: artMax, allowCanvas: !suppressSquareCanvas)
                    }
                }
                .frame(width: leftWidth)
                .frame(maxHeight: .infinity)

                VStack(spacing: compact ? 8 : 12) {
                    Spacer(minLength: 0)
                    titleRow(compact: compact)
                    scrubberRow(accent: accent)
                    transportRow(compact: compact, accent: accent)
                    expandableUtilityDeck(accent: accent)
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
        let variant = glassVariant
        return RealGlassContainer(spacing: 16) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.isNowPlayingPresented = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .realLiquidGlass(in: Circle(), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                        .realGlassEffectID("kavTopDismiss", in: kavDeckNS)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Collapse Now Playing")

                Spacer(minLength: 4)

                VStack(spacing: 2) {
                    if let badge = qualityBadgeText {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(stageAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .realLiquidGlass(in: Capsule(style: .continuous), variant: variant, tint: stageAccent, tintOpacity: 0.2, interactive: false, fallbackColor: stageAccent.opacity(0.22))
                    } else {
                        Text("PLAYING FROM")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    Text(playbackState.queue.sourceLabel)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    KavsoftAirPlayRouteButton(tintColor: .white, activeTintColor: UIColor(stageAccent))
                        .frame(width: 44, height: 44)
                        .realLiquidGlass(in: Circle(), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                        .realGlassEffectID("kavTopAirPlay", in: kavDeckNS)
                        .contentShape(Circle())
                        .accessibilityLabel("Audio Route")

                    Menu {
                        Button { showEqualizerSheet = true } label: { Label("Audio Studio & EQ", systemImage: "slider.horizontal.3") }
                        Button { showQueueSheet = true } label: { Label("Up Next Queue", systemImage: "list.bullet") }
                        if currentTrack != nil {
                            Button { showShareCardSheet = true } label: { Label("Share Lyric Card", systemImage: "quote.bubble") }
                            Button { showTagEditorSheet = true } label: { Label("Edit Audio Tags", systemImage: "tag") }
                            downloadMenuItems
                        }
                        Button { showListenTogetherSheet = true } label: { Label("Listen Together", systemImage: "person.2.wave.2") }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .realLiquidGlass(in: Circle(), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                            .realGlassEffectID("kavTopMenu", in: kavDeckNS)
                            .contentShape(Circle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .accessibilityLabel("More options")
                }
            }
            .padding(.horizontal, max(layout.metrics.screenPadding, 14))
        }
    }

    // MARK: Hero Artwork & Canvas

    private func artworkHero(side: CGFloat, allowCanvas: Bool) -> some View {
        let canvasState = appModel.playback.canvasState
        let canvasOn = canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let shape = RoundedRectangle(cornerRadius: LastWaveRadius.artworkHero, style: .continuous)
        let isPlaying = playbackState.isPlaying

        return ZStack {
            ArtworkImage(url: currentTrack?.artworkUrl, cornerRadius: LastWaveRadius.artworkHero, symbol: "music.note", size: side)

            if allowCanvas, canvasOn, let canvas = canvasState.current {
                CanvasVideoView(
                    url: canvas.localSquareVideoURL ?? canvas.videoURL,
                    isEnabled: true,
                    fallbackURL: canvas.fallbackURL
                ) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { isCanvasReady = true }
                }
                .opacity(isCanvasReady ? 1 : 0)
                .clipShape(shape)
            }
        }
        .frame(width: side, height: side)
        .matchedGeometryEffect(id: "playerArtwork", in: namespace)
        .overlay(shape.strokeBorder(Color.white.opacity(0.20), lineWidth: 0.85))
        .shadow(color: .black.opacity(0.50), radius: 30, x: 0, y: 18)
        .shadow(color: stageAccent.opacity(isPlaying ? 0.30 : 0.10), radius: 36, x: 0, y: 10)
        .scaleEffect((isPlaying && !reduceMotion) ? 1.012 : 1.0)
        .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: isPlaying)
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
            if let seekFlashText {
                HStack {
                    if seekFlashForward { Spacer() }
                    VStack(spacing: 4) {
                        Image(systemName: seekFlashForward ? "goforward.10" : "gobackward.10")
                            .font(.title2.weight(.bold))
                        Text(seekFlashText)
                            .font(.caption.weight(.bold).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .realLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), variant: .clear, interactive: false, fallbackColor: Color.black.opacity(0.55))
                    .padding(.horizontal, 28)
                    if !seekFlashForward { Spacer() }
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.88)))
            }
        }
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > 64, abs(dx) > abs(dy) * 1.4 else { return }
                    skipPulse += 1
                    Task {
                        if dx < 0 { await appModel.playback.skipNext() }
                        else { await appModel.playback.skipPrevious() }
                    }
                }
        )
    }

    private func lyricsCardStage(compact: Bool) -> some View {
        LyricsView(isExpanded: true) {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                showLyrics = false
            }
        }
        .padding(compact ? 8 : 12)
        .background(
            RoundedRectangle(cornerRadius: LastWaveRadius.hero, style: .continuous)
                .fill(theme.surface.opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: LastWaveRadius.hero, style: .continuous)
                .strokeBorder(theme.hairlineBorder, lineWidth: 0.8)
        )
        .padding(.horizontal, layout.metrics.screenPadding)
    }

    private func titleRow(compact: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(currentTrack?.title ?? "Not Playing")
                    .font(compact ? .title3.weight(.bold) : .title2.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.84)
                Text(currentTrack?.artist ?? "Pick a track to listen")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let track = currentTrack {
                let isFav = appModel.isFavorite(trackId: track.id)
                Button {
                    favPulse += 1
                    Task { await appModel.toggleFavorite(for: track) }
                } label: {
                    Image(systemName: isFav ? "heart.fill" : "heart")
                        .font(.title2)
                        .foregroundStyle(isFav ? stageAccent : .white)
                        .symbolEffect(.bounce, value: reduceMotion ? false : isFav)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.88)
                .accessibilityLabel(isFav ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .padding(.horizontal, layout.metrics.screenPadding)
    }

    private func scrubberRow(accent: Color) -> some View {
        let duration = max(playbackState.durationMs, 1)
        let current = isScrubbing ? scrubPositionMs : Double(max(playbackState.positionMs, 0))
        let fraction = min(max(current / Double(duration), 0), 1)
        let elapsed = Int64(max(0, current))
        let remaining = max(0, playbackState.durationMs - elapsed)

        return VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                let trackHeight: CGFloat = isScrubbing ? 6 : 4.5
                let thumbDiameter: CGFloat = isScrubbing ? 17 : 12
                let filledW = width * CGFloat(fraction)
                let thumbX = max(0, min(width - thumbDiameter, filledW - thumbDiameter / 2))

                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.22)).frame(height: trackHeight)
                    Capsule()
                        .fill(LinearGradient(colors: [accent, theme.accentSecondary], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(fraction > 0 ? trackHeight : 0, filledW), height: trackHeight)
                    Circle()
                        .fill(Color.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .white.opacity(isScrubbing ? 0.72 : 0.42), radius: isScrubbing ? 8 : 4)
                        .offset(x: thumbX)
                }
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: isScrubbing)
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isScrubbing = true
                            let f = min(max(value.location.x / width, 0), 1)
                            scrubPositionMs = Double(playbackState.durationMs) * Double(f)
                        }
                        .onEnded { value in
                            let f = min(max(value.location.x / width, 0), 1)
                            let target = Int64(Double(playbackState.durationMs) * Double(f))
                            scrubPositionMs = Double(target)
                            Task { @MainActor in
                                await appModel.playback.seek(toMs: target)
                                isScrubbing = false
                            }
                        }
                )
            }
            .frame(height: 44)

            HStack {
                Text(formatTime(elapsed))
                    .foregroundStyle(isScrubbing ? accent : .white.opacity(0.76))
                Spacer()
                Text(playbackState.durationMs > 0 ? "-\(formatTime(remaining))" : "--:--")
                    .foregroundStyle(.white.opacity(0.72))
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
        }
    }

    private func transportRow(compact: Bool, accent: Color) -> some View {
        let playSize: CGFloat = compact ? 60 : 68
        let playGlyph: CGFloat = compact ? 24 : 28

        return HStack(spacing: 0) {
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Image(systemName: playbackState.queue.shuffleEnabled ? "shuffle.circle.fill" : "shuffle")
                    .font(.title3)
                    .foregroundStyle(playbackState.queue.shuffleEnabled ? accent : .white.opacity(0.78))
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
                playPulse += 1
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [accent, accent.mixed(with: theme.accentSecondary, fraction: 0.30)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: playSize, height: playSize)
                        .shadow(color: accent.opacity(0.42), radius: 16, y: 6)
                    Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: playGlyph, weight: .bold))
                        .foregroundStyle(accent.contrastingForeground)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .offset(x: playbackState.isPlaying ? 0 : 2)
                        .opacity(playbackState.isBuffering ? 0.22 : 1)
                    if playbackState.isBuffering {
                        ProgressView().tint(accent.contrastingForeground)
                    }
                }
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
                    .foregroundStyle(playbackState.queue.repeatMode != .off ? accent : .white.opacity(0.78))
                    .frame(width: 44, height: 44)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Repeat")
        }
    }

    private func expandableUtilityDeck(accent: Color) -> some View {
        let queueCount = playbackState.queue.items.count
        let variant = glassVariant
        let hapticsOn = appModel.playback.hapticsEngine.state.config.enabled
        let canvasOn = appModel.playback.canvasState.isEnabled
        let sleepActive = playbackState.sleepTimerEndOfTrack || playbackState.sleepTimerRemainingSeconds != nil

        return RealGlassContainer(spacing: 18) {
            VStack(spacing: 8) {
                if isUtilityExpanded {
                    HStack(spacing: 8) {
                        Button {
                            canvasPulse += 1
                            appModel.playback.toggleCanvas()
                        } label: {
                            circleGlassIcon(symbol: canvasOn ? "play.rectangle.fill" : "play.rectangle", active: canvasOn, accent: accent, variant: variant)
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .realGlassEffectID("kavCanvasBtn", in: kavDeckNS)
                        .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                        .realGlassTransitionMatched()
                        .accessibilityLabel("Canvas")

                        Button {
                            appModel.playback.hapticsEngine.toggle()
                        } label: {
                            circleGlassIcon(symbol: "waveform.path.ecg", active: hapticsOn, accent: accent, variant: variant)
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .realGlassEffectID("kavHapticsBtn", in: kavDeckNS)
                        .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                        .realGlassTransitionMatched()
                        .accessibilityLabel("Music Haptics")

                        Menu {
                            Button("Off") { appModel.playback.clearSleepTimer() }
                            Button("End of Track") { appModel.playback.setSleepTimerAtEndOfTrack() }
                            Divider()
                            Button("15 Minutes") { appModel.playback.setSleepTimer(seconds: 900) }
                            Button("30 Minutes") { appModel.playback.setSleepTimer(seconds: 1800) }
                            Button("60 Minutes") { appModel.playback.setSleepTimer(seconds: 3600) }
                        } label: {
                            circleGlassIcon(symbol: sleepActive ? "timer.circle.fill" : "timer", active: sleepActive, accent: accent, variant: variant)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .realGlassEffectID("kavSleepBtn", in: kavDeckNS)
                        .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                        .realGlassTransitionMatched()
                        .accessibilityLabel("Sleep Timer")

                        if currentTrack != nil {
                            Button {
                                showShareCardSheet = true
                            } label: {
                                circleGlassIcon(symbol: "quote.bubble", active: false, accent: accent, variant: variant)
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .zoomTransitionSource(id: "kavShare", in: kavSheetNS)
                            .realGlassEffectID("kavShareBtn", in: kavDeckNS)
                            .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Share Lyric Card")

                            Button {
                                showTagEditorSheet = true
                            } label: {
                                circleGlassIcon(symbol: "tag", active: false, accent: accent, variant: variant)
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .zoomTransitionSource(id: "kavTags", in: kavSheetNS)
                            .realGlassEffectID("kavTagsBtn", in: kavDeckNS)
                            .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Edit Tags")
                        }

                        Button {
                            showListenTogetherSheet = true
                        } label: {
                            circleGlassIcon(symbol: "person.2.wave.2", active: false, accent: accent, variant: variant)
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .zoomTransitionSource(id: "kavJam", in: kavSheetNS)
                        .realGlassEffectID("kavJamBtn", in: kavDeckNS)
                        .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                        .realGlassTransitionMaterialize()
                        .accessibilityLabel("Listen Together")
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                }

                HStack(spacing: 8) {
                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            showLyrics.toggle()
                        }
                    } label: {
                        pillGlassLabel("Lyrics", symbol: showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics, accent: accent, variant: variant)
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .realGlassEffectID("kavLyricsBtn", in: kavDeckNS)
                    .accessibilityLabel("Lyrics")

                    Button {
                        showEqualizerSheet = true
                    } label: {
                        pillGlassLabel("Studio", symbol: "slider.vertical.3", active: false, accent: accent, variant: variant)
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .zoomTransitionSource(id: "kavStudio", in: kavSheetNS)
                    .realGlassEffectID("kavStudioBtn", in: kavDeckNS)
                    .accessibilityLabel("Studio")

                    Button {
                        showQueueSheet = true
                    } label: {
                        pillGlassLabel(queueCount > 1 ? "Queue · \(queueCount)" : "Queue", symbol: "list.bullet", active: false, accent: accent, variant: variant)
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .zoomTransitionSource(id: "kavQueue", in: kavSheetNS)
                    .realGlassEffectID("kavQueueBtn", in: kavDeckNS)
                    .accessibilityLabel("Queue")

                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            isUtilityExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isUtilityExpanded ? "xmark" : "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(isUtilityExpanded ? accent : .white)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .frame(width: 44, height: 44)
                            .realLiquidGlass(in: Circle(), variant: variant, tint: isUtilityExpanded ? accent : nil, tintOpacity: 0.24, interactive: true, fallbackColor: Color.white.opacity(0.14))
                            .contentShape(Circle())
                    }
                    .pressScaleFeedback(scale: 0.90)
                    .realGlassEffectID("kavHub", in: kavDeckNS)
                    .realGlassEffectUnion(id: "kavCluster", namespace: kavDeckNS)
                    .accessibilityLabel(isUtilityExpanded ? "Close tools" : "Expand glass tools")
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func pillGlassLabel(_ title: String, symbol: String, active: Bool, accent: Color, variant: GlassStyleVariant) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .foregroundStyle(active ? accent : .white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .realLiquidGlass(in: Capsule(style: .continuous), variant: variant, tint: active ? accent : nil, tintOpacity: 0.24, interactive: true, fallbackColor: (active ? accent : Color.white).opacity(active ? 0.24 : 0.14))
            .contentShape(Capsule(style: .continuous))
    }

    private func circleGlassIcon(symbol: String, active: Bool, accent: Color, variant: GlassStyleVariant) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(active ? accent : .white)
            .frame(width: 44, height: 44)
            .realLiquidGlass(in: Circle(), variant: variant, tint: active ? accent : nil, tintOpacity: 0.24, interactive: true, fallbackColor: (active ? accent : Color.white).opacity(active ? 0.24 : 0.14))
            .contentShape(Circle())
    }

    @ViewBuilder
    private var downloadMenuItems: some View {
        if let track = currentTrack {
            let downloaded = appModel.downloads.contains(where: { $0.id == track.id })
            if downloaded {
                Button { Task { await appModel.removeDownload(track) } } label: {
                    Label("Remove Download", systemImage: "trash")
                }
            } else {
                Button { appModel.downloadTrack(track) } label: {
                    Label("Download for Offline", systemImage: "arrow.down.circle")
                }
            }
        }
    }

    private var qualityBadgeText: String? {
        if let specs = playbackState.audioSpecs {
            if specs.isHiRes { return "HI-RES \(Int(specs.outputSampleRateHz / 1000))kHz" }
            if specs.isLossless { return "LOSSLESS" }
            return specs.sourceName
        }
        return playbackState.playingQualityTier?.displayName
    }

    private var repeatIcon: String {
        switch playbackState.queue.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat.circle.fill"
        case .one: return "repeat.1.circle.fill"
        }
    }

    private func jumpSeek(_ deltaMs: Int64, label: String, forward: Bool) {
        let dur = playbackState.durationMs
        let raw = playbackState.positionMs + deltaMs
        let target = dur > 0 ? max(0, min(dur, raw)) : max(0, raw)
        seekFlashForward = forward
        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) { seekFlashText = label }
        seekFlashTask?.cancel()
        seekFlashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { seekFlashText = nil }
        }
        Task { @MainActor in await appModel.playback.seek(toMs: target) }
    }

    private func formatTime(_ ms: Int64) -> String {
        let s = max(0, ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

@MainActor
private struct KavsoftAirPlayRouteButton: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = .white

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
    }
}