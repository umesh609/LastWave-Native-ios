import AVKit
import SwiftUI
import UIKit


struct KavsoftPlayerView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lastWaveRootTopInset) private var rootTopInset

    @Namespace private var kavDeckNS
    @Namespace private var kavSheetNS

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var isCanvasReady = false
    @State private var showLyrics = false
    @State private var isUtilityExpanded = false
    @State private var isSplitStage = false
    @State private var showQueueSheet = false
    @State private var showEqualizerSheet = false
    @State private var showTagEditorSheet = false
    @State private var showShareCardSheet = false
    @State private var showListenTogetherSheet = false
    @State private var showStandBySheet = false
    @State private var seekFlashText: String?
    @State private var seekFlashForward = true
    @State private var seekFlashTask: Task<Void, Never>?
    @State private var playPulse = 0
    @State private var skipPulse = 0
    @State private var favPulse = 0
    @State private var canvasPulse = 0
    @State private var gradientColors: [Color] = []
    @State private var dragOffsetY: CGFloat = 0
    @State private var isDraggingDismiss = false
    @State private var stageInsets = EdgeInsets()

    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }
    private var stageAccent: Color { theme.readableAccent(against: Color(hex: 0x141416)) }

    private var fallbackGradientColors: [Color] {
        let base = theme.meshColors(alpha: 0.95)
        if base.count >= 4 {
            return [
                base[0].mixed(with: .black, fraction: 0.35),
                base[min(4, base.count - 1)].mixed(with: .black, fraction: 0.42),
                base[2].mixed(with: .black, fraction: 0.58),
                Color(hex: 0x090A0E)
            ]
        }
        return [Color(hex: 0x1D2538), Color(hex: 0x261E3A), Color(hex: 0x12141E), Color(hex: 0x08090D)]
    }

    private var glassVariant: GlassStyleVariant {
        let canvas = appModel.playback.canvasState.current
        let active = appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && canvas != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        return active ? .clear : .regular
    }

    var body: some View {
        let canvas = appModel.playback.canvasState.current
        let canvasOn = appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let tallCandidate = canvas?.localTallVideoURL ?? canvas?.tallURL
        let showTallBackdrop = canvasOn && !isSplitStage && !showLyrics && tallCandidate != nil
        let cacheKey = currentTrack.flatMap { track in
            let raw = track.artworkUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return raw.isEmpty ? nil : "\(track.id)|\(raw)"
        }
        let cachedColors = cacheKey.flatMap { KavsoftArtworkGradient.shared.cachedColors(for: $0) }
        let activeGradientColors = !gradientColors.isEmpty ? gradientColors : (cachedColors ?? fallbackGradientColors)
        let primaryTint = activeGradientColors.dropFirst().first ?? stageAccent
        let pullDown = max(0, dragOffsetY)
        let rubberOffsetY: CGFloat = dragOffsetY >= 0 ? dragOffsetY : -pow(-dragOffsetY, 0.72) * 0.45
        let dragProgress = min(max(pullDown / 280.0, 0), 1.0)
        let dragScale = reduceMotion ? 1.0 : (1.0 - dragProgress * 0.085)
        let cardCornerRadius: CGFloat = dragProgress * 44.0
        let backdropDimOpacity = 0.46 * (1.0 - dragProgress)
        let taskKey = "\(currentTrack?.id ?? "")|\(currentTrack?.artworkUrl ?? "")"

        ZStack {
            GeometryReader { fullGeo in
                let topInset = max(stageInsets.top, rootTopInset)
                let bottomInset = stageInsets.bottom
                let leadingInset = stageInsets.leading
                let trailingInset = stageInsets.trailing
                let safeSize = CGSize(
                    width: max(1, fullGeo.size.width - leadingInset - trailingInset),
                    height: max(1, fullGeo.size.height - topInset - bottomInset)
                )
                let isSplit = safeSize.width > safeSize.height && (sizeClass == .regular || safeSize.width >= 540)
                let isCompact = safeSize.height < 640
                let tallHere = canvasOn && !isSplit && !showLyrics && tallCandidate != nil

                ZStack {
                    Color.black
                        .opacity(backdropDimOpacity)
                        .frame(width: fullGeo.size.width, height: fullGeo.size.height)

                    ZStack {
                        LinearGradient(
                            colors: activeGradientColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )

                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.20), location: 0.0),
                                .init(color: .black.opacity(0.08), location: 0.36),
                                .init(color: .black.opacity(0.48), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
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
                            .allowsHitTesting(false)
                        } else if isSplitStage {
                            LinearGradient(
                                colors: [.black.opacity(0.08), .black.opacity(0.36)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }

                        Group {
                            if isSplit {
                                splitBody(size: safeSize, compact: isCompact, suppressSquareCanvas: tallHere, glassTint: primaryTint)
                                    .frame(width: safeSize.width, height: safeSize.height)
                            } else {
                                portraitBody(size: safeSize, compact: isCompact, suppressSquareCanvas: tallHere, glassTint: primaryTint)
                                    .frame(width: safeSize.width, height: safeSize.height)
                            }
                        }
                        .padding(.top, topInset)
                        .padding(.bottom, bottomInset)
                        .padding(.leading, leadingInset)
                        .padding(.trailing, trailingInset)
                    }
                    .frame(width: fullGeo.size.width, height: fullGeo.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(dragProgress * 0.24), lineWidth: 1.0)
                    )
                    .matchedGeometryEffect(id: "kavPlayerCard", in: namespace)
                    .scaleEffect(dragScale)
                    .offset(y: rubberOffsetY)
                    .onChange(of: isSplit, initial: true) { _, val in
                        if isSplitStage != val { isSplitStage = val }
                    }
                }
            }
            .ignoresSafeArea(.all)
        }
        .background {
            GeometryReader { insetGeo in
                Color.clear
                    .onChange(of: insetGeo.safeAreaInsets, initial: true) { _, insets in
                        if stageInsets != insets { stageInsets = insets }
                    }
            }
        }
        .foregroundStyle(.white)
        .task(id: taskKey) {
            isCanvasReady = false
            guard let track = currentTrack else {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) {
                    gradientColors = fallbackGradientColors
                }
                return
            }
            let gradientFallback = fallbackGradientColors
            let meshFallback = theme.meshColors(alpha: 0.95)
            async let extractedTask = KavsoftArtworkGradient.shared.colors(for: track, fallback: gradientFallback)
            async let meshTask: Void = appModel.refreshArtworkColors(for: track, fallback: meshFallback)
            async let canvasTask: Void = appModel.playback.prepareCanvasForCurrentTrackIfNeeded()
            let extracted = await extractedTask
            _ = await (meshTask, canvasTask)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) {
                gradientColors = extracted
            }
        }
        .onChange(of: canvasOn) { _, active in
            if !active { isCanvasReady = false }
        }
        .onDisappear {
            seekFlashTask?.cancel()
            seekFlashTask = nil
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    guard !isScrubbing else { return }
                    if showLyrics && !isDraggingDismiss && value.startLocation.y > 140 {
                        return
                    }
                    let dy = value.translation.height
                    let dx = value.translation.width
                    if !isDraggingDismiss {
                        guard dy > 8, abs(dy) > abs(dx) * 1.15 else { return }
                        isDraggingDismiss = true
                    }
                    dragOffsetY = max(-40, dy)
                }
                .onEnded { value in
                    let hasVerticalPull = isDraggingDismiss || (!showLyrics && !isScrubbing && value.translation.height > 80 && abs(value.translation.height) > abs(value.translation.width) * 1.15)
                    guard hasVerticalPull else {
                        if dragOffsetY != 0 {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                dragOffsetY = 0
                                isDraggingDismiss = false
                            }
                        }
                        return
                    }
                    let shouldDismiss = value.translation.height > 105 || value.predictedEndTranslation.height > 230
                    if shouldDismiss {
                        isDraggingDismiss = false
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            appModel.isNowPlayingPresented = false
                        }
                    } else {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            dragOffsetY = 0
                            isDraggingDismiss = false
                        }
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
        .fullScreenCover(isPresented: $showStandBySheet) {
            StandByLyricView()
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.9), trigger: favPulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }

    private func portraitBody(size: CGSize, compact: Bool, suppressSquareCanvas: Bool, glassTint: Color) -> some View {
        let widthBound = max(140, size.width - (layout.metrics.screenPadding * 2 + 16))
        let artMax = min(layout.metrics.heroArtworkSize * (compact ? 1.04 : 1.18), min(widthBound, size.height * (compact ? 0.30 : 0.37)))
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
                scrubberRow(accent: accent, glassTint: glassTint)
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

    private func splitBody(size: CGSize, compact: Bool, suppressSquareCanvas: Bool, glassTint: Color) -> some View {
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
                    scrubberRow(accent: accent, glassTint: glassTint)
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

    private var topBar: some View {
        let variant = glassVariant
        return RealGlassContainer(spacing: 16) {
            HStack(spacing: 6) {
                Button {
                    isDraggingDismiss = false
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        dragOffsetY = 0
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
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .realLiquidGlass(in: Capsule(style: .continuous), variant: variant, tint: stageAccent, tintOpacity: 0.34, interactive: false, fallbackColor: stageAccent.opacity(0.36))
                            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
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
                        if let track = currentTrack {
                            Button { appModel.openArtist(for: track) } label: { Label("View Artist", systemImage: "person.crop.circle") }
                            Button { showShareCardSheet = true } label: { Label("Share Lyric Card", systemImage: "quote.bubble") }
                            Button { showTagEditorSheet = true } label: { Label("Edit Audio Tags", systemImage: "tag") }
                            downloadMenuItems
                        }
                        Button { appModel.playback.cyclePlaybackSpeed() } label: { Label("Cycle Speed", systemImage: "speedometer") }
                        Button { appModel.playback.cycleSleepTimer() } label: { Label("Cycle Sleep Timer", systemImage: "moon.zzz") }
                        Button { showStandBySheet = true } label: { Label("StandBy Clock & Lyrics", systemImage: "clock") }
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
        .matchedGeometryEffect(id: "kavPlayerArtwork", in: namespace)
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
                    .matchedGeometryEffect(id: "kavPlayerTitle", in: namespace, properties: .position)
                if let track = currentTrack {
                    Button {
                        appModel.openArtist(for: track)
                    } label: {
                        HStack(spacing: 4) {
                            Text(track.artist)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.80))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .matchedGeometryEffect(id: "kavPlayerArtist", in: namespace, properties: .position)
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pressScaleFeedback(scale: 0.97)
                    .accessibilityLabel("View artist \(track.artist)")
                } else {
                    Text("Pick a track to listen")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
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

    private func scrubberRow(accent: Color, glassTint: Color) -> some View {
        let duration = max(playbackState.durationMs, 1)
        let current = isScrubbing ? scrubPositionMs : Double(max(playbackState.positionMs, 0))
        let fraction = min(max(current / Double(duration), 0), 1)
        let elapsed = Int64(max(0, current))
        let remaining = max(0, playbackState.durationMs - elapsed)
        let variant = glassVariant
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                let trackHeight: CGFloat = isScrubbing ? 6 : 4.5
                let thumbDiameter: CGFloat = isScrubbing ? 17 : 12
                let filledW = width * CGFloat(fraction)
                let thumbX = max(0, min(width - thumbDiameter, filledW - thumbDiameter / 2))

                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.24)).frame(height: trackHeight)
                    Capsule()
                        .fill(LinearGradient(colors: [.white, accent], startPoint: .leading, endPoint: .trailing))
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
            .frame(height: 36)

            HStack {
                Text(formatTime(elapsed))
                    .foregroundStyle(isScrubbing ? accent : .white.opacity(0.84))
                Spacer()
                Text(playbackState.durationMs > 0 ? "-\(formatTime(remaining))" : "--:--")
                    .foregroundStyle(.white.opacity(0.78))
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .realLiquidGlass(
            in: shape,
            variant: variant,
            tint: glassTint,
            tintOpacity: 0.14,
            interactive: false,
            fallbackColor: Color.white.opacity(0.10)
        )
        .overlay(shape.strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.26), radius: 14, x: 0, y: 6)
    }

    private func transportRow(compact: Bool, accent: Color) -> some View {
        let playSize: CGFloat = compact ? 60 : 68
        let playGlyph: CGFloat = compact ? 24 : 28
        let variant = glassVariant
        let shuffleOn = playbackState.queue.shuffleEnabled
        let repeatOn = playbackState.queue.repeatMode != .off

        return RealGlassContainer(spacing: 10) {
            HStack(spacing: 0) {
                Button {
                    appModel.playback.toggleShuffle()
                } label: {
                    Image(systemName: shuffleOn ? "shuffle.circle.fill" : "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(shuffleOn ? accent : .white.opacity(0.92))
                        .frame(width: 44, height: 44)
                        .realLiquidGlass(
                            in: Circle(),
                            variant: variant,
                            tint: shuffleOn ? accent : nil,
                            tintOpacity: 0.24,
                            interactive: true,
                            fallbackColor: (shuffleOn ? accent : Color.white).opacity(shuffleOn ? 0.22 : 0.12)
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(shuffleOn ? 0.34 : 0.18), lineWidth: 0.7))
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.90)
                .realGlassEffectID("kavShuffleCtrl", in: kavDeckNS)
                .accessibilityLabel("Shuffle")

                Spacer(minLength: 4)

                Button {
                    skipPulse += 1
                    Task { await appModel.playback.skipPrevious() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(compact ? .title3.weight(.semibold) : .title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .realLiquidGlass(
                            in: Circle(),
                            variant: variant,
                            tint: nil,
                            tintOpacity: 0.14,
                            interactive: true,
                            fallbackColor: Color.white.opacity(0.14)
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.24), radius: 10, x: 0, y: 4)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.88)
                .realGlassEffectID("kavPrevCtrl", in: kavDeckNS)
                .accessibilityLabel("Previous Track")

                Spacer(minLength: 4)

                Button {
                    playPulse += 1
                    Task { await appModel.playback.togglePlayPause() }
                } label: {
                    ZStack {
                        Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: playGlyph, weight: .bold))
                            .foregroundStyle(.white)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .offset(x: playbackState.isPlaying ? 0 : 2)
                            .opacity(playbackState.isBuffering ? 0.22 : 1)
                        if playbackState.isBuffering {
                            ProgressView().tint(.white)
                        }
                    }
                    .frame(width: playSize, height: playSize)
                    .realLiquidGlass(
                        in: Circle(),
                        variant: variant,
                        tint: accent,
                        tintOpacity: 0.42,
                        interactive: true,
                        fallbackColor: accent.opacity(0.72)
                    )
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.36), lineWidth: 1.0))
                    .shadow(color: accent.opacity(0.36), radius: 18, x: 0, y: 8)
                    .matchedGeometryEffect(id: "kavPlayerPlayPause", in: namespace, properties: .position)
                    .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.92)
                .realGlassEffectID("kavPlayCtrl", in: kavDeckNS)
                .accessibilityLabel(playbackState.isPlaying ? "Pause" : "Play")

                Spacer(minLength: 4)

                Button {
                    skipPulse += 1
                    Task { await appModel.playback.skipNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(compact ? .title3.weight(.semibold) : .title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .realLiquidGlass(
                            in: Circle(),
                            variant: variant,
                            tint: nil,
                            tintOpacity: 0.14,
                            interactive: true,
                            fallbackColor: Color.white.opacity(0.14)
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.24), radius: 10, x: 0, y: 4)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.88)
                .realGlassEffectID("kavNextCtrl", in: kavDeckNS)
                .accessibilityLabel("Next Track")

                Spacer(minLength: 4)

                Button {
                    appModel.playback.cycleRepeatMode()
                } label: {
                    Image(systemName: repeatIcon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(repeatOn ? accent : .white.opacity(0.92))
                        .frame(width: 44, height: 44)
                        .realLiquidGlass(
                            in: Circle(),
                            variant: variant,
                            tint: repeatOn ? accent : nil,
                            tintOpacity: 0.24,
                            interactive: true,
                            fallbackColor: (repeatOn ? accent : Color.white).opacity(repeatOn ? 0.22 : 0.12)
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(repeatOn ? 0.34 : 0.18), lineWidth: 0.7))
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.90)
                .realGlassEffectID("kavRepeatCtrl", in: kavDeckNS)
                .accessibilityLabel("Repeat")
            }
        }
    }

    private func expandableUtilityDeck(accent: Color) -> some View {
        let queueCount = playbackState.queue.items.count
        let variant = glassVariant
        let hapticsOn = appModel.playback.hapticsEngine.state.config.enabled
        let canvasOn = appModel.playback.canvasState.isEnabled
        let sleepActive = playbackState.sleepTimerEndOfTrack || playbackState.sleepTimerRemainingSeconds != nil
        let currentSpeed = appModel.playback.audioEngine.effects.rate
        let speedActive = abs(currentSpeed - 1.0) > 0.01

        return VStack(spacing: 10) {
            if isUtilityExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    RealGlassContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            Button {
                                canvasPulse += 1
                                appModel.playback.toggleCanvas()
                            } label: {
                                circleGlassIcon(symbol: canvasOn ? "play.rectangle.fill" : "play.rectangle", active: canvasOn, accent: accent, variant: variant)
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("kavCanvasBtn", in: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Canvas")

                            Button {
                                appModel.playback.hapticsEngine.toggle()
                            } label: {
                                circleGlassIcon(symbol: "waveform.path.ecg", active: hapticsOn, accent: accent, variant: variant)
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("kavHapticsBtn", in: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Music Haptics")

                            Button {
                                appModel.playback.cyclePlaybackSpeed()
                            } label: {
                                Text(speedActive ? String(format: "%.2gx", currentSpeed) : "1x")
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(speedActive ? accent : .white)
                                    .frame(width: 44, height: 44)
                                    .realLiquidGlass(in: Circle(), variant: variant, tint: speedActive ? accent : nil, tintOpacity: 0.24, interactive: true, fallbackColor: (speedActive ? accent : Color.white).opacity(speedActive ? 0.22 : 0.14))
                                    .contentShape(Circle())
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("kavSpeedBtn", in: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Cycle Playback Speed")

                            Button {
                                appModel.playback.cycleSleepTimer()
                            } label: {
                                circleGlassIcon(symbol: sleepActive ? "moon.zzz.fill" : "moon.zzz", active: sleepActive, accent: accent, variant: variant)
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .contextMenu {
                                Button("Off") { appModel.playback.clearSleepTimer() }
                                Button("End of Track") { appModel.playback.setSleepTimerAtEndOfTrack() }
                                Button("15 Minutes") { appModel.playback.setSleepTimer(seconds: 900) }
                                Button("30 Minutes") { appModel.playback.setSleepTimer(seconds: 1800) }
                                Button("60 Minutes") { appModel.playback.setSleepTimer(seconds: 3600) }
                            }
                            .realGlassEffectID("kavSleepBtn", in: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Cycle Sleep Timer")

                            Button {
                                showStandBySheet = true
                            } label: {
                                circleGlassIcon(symbol: "clock", active: false, accent: accent, variant: variant)
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("kavStandByBtn", in: kavDeckNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("StandBy Clock and Lyrics")

                            if currentTrack != nil {
                                Button {
                                    showShareCardSheet = true
                                } label: {
                                    circleGlassIcon(symbol: "quote.bubble", active: false, accent: accent, variant: variant)
                                }
                                .pressScaleFeedback(scale: 0.90)
                                .zoomTransitionSource(id: "kavShare", in: kavSheetNS)
                                .realGlassEffectID("kavShareBtn", in: kavDeckNS)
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
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Listen Together")
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            RealGlassContainer(spacing: 8) {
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
                    .accessibilityLabel(isUtilityExpanded ? "Close tools" : "Expand glass tools")
                }
            }
        }
        .frame(maxWidth: .infinity)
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
            .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(active ? 0.34 : 0.20), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
            .contentShape(Capsule(style: .continuous))
    }

    private func circleGlassIcon(symbol: String, active: Bool, accent: Color, variant: GlassStyleVariant) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(active ? accent : .white)
            .frame(width: 44, height: 44)
            .realLiquidGlass(in: Circle(), variant: variant, tint: active ? accent : nil, tintOpacity: 0.24, interactive: true, fallbackColor: (active ? accent : Color.white).opacity(active ? 0.24 : 0.14))
            .overlay(Circle().strokeBorder(Color.white.opacity(active ? 0.34 : 0.20), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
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