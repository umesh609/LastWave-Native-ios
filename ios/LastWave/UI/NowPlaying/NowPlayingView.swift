import AVKit
import SwiftUI
import UIKit


struct NowPlayingView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var deckMorphNS
    @Namespace private var sheetZoomNS

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var showLyrics = false
    @State private var isUtilityExpanded = false
    @State private var showQueueSheet = false
    @State private var showEqualizerSheet = false
    @State private var showTagEditorSheet = false
    @State private var showShareCardSheet = false
    @State private var showListenTogetherSheet = false
    @State private var showStandBySheet = false
    @State private var seekFlashText: String?
    @State private var seekFlashIsForward = true
    @State private var seekFlashTask: Task<Void, Never>?
    @State private var playTogglePulse = 0
    @State private var skipPulse = 0
    @State private var favoritePulse = 0
    @State private var canvasPulse = 0

    private var useClearGlass: Bool {
        appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil
    }

    private var glassVariant: GlassStyleVariant {
        useClearGlass ? .clear : .regular
    }

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    private var stageAccent: Color {
        theme.readableAccent(against: Color(hex: 0x141416), minimumRatio: 5.5)
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea(.all)

            stageBackground(isSplit: false)
                .ignoresSafeArea(.all)

            GeometryReader { geo in
                let isSplit = geo.size.width > geo.size.height && (layout.metrics.isTablet || geo.size.width >= 540)
                let isCompactHeight = geo.size.height < 600

                ZStack {
                    if isSplit {
                        LinearGradient(
                            colors: [.black.opacity(0.05), .black.opacity(0.34)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .ignoresSafeArea(.all)
                        splitLayout(size: geo.size, compact: isCompactHeight)
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        portraitLayout(size: geo.size, compact: isCompactHeight)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea(.all))
        .presentationBackground(Color.black)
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
                    guard !isScrubbing,
                          (value.translation.height > 110 || value.predictedEndTranslation.height > 240),
                          abs(value.translation.height) > abs(value.translation.width) * 1.15 else { return }
                    appModel.isNowPlayingPresented = false
                }
        )
        .sheet(isPresented: $showQueueSheet) {
            QueueSheet()
                .zoomSheetPresentation(sourceID: "queue", in: sheetZoomNS)
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
                .zoomSheetPresentation(sourceID: "studio", in: sheetZoomNS)
        }
        .sheet(isPresented: $showTagEditorSheet) {
            if let track = currentTrack {
                TagEditorSheet(track: track)
            }
        }
        .sheet(isPresented: $showShareCardSheet) {
            if let track = currentTrack {
                ShareLyricCardSheet(track: track)
                    .zoomSheetPresentation(sourceID: "share", in: sheetZoomNS)
            }
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack {
                ListenTogetherView()
            }
            .zoomSheetPresentation(sourceID: "jam", in: sheetZoomNS)
        }
        .fullScreenCover(isPresented: $showStandBySheet) {
            StandByLyricView()
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playTogglePulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.9), trigger: favoritePulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }


    @ViewBuilder
    private func stageBackground(isSplit: Bool) -> some View {
        ZStack {
            NowPlayingBackdrop(
                artworkUrl: currentTrack?.artworkUrl,
                meshColors: appModel.artworkMeshColors.isEmpty
                    ? theme.meshColors(alpha: 0.95)
                    : appModel.artworkMeshColors,
                transitionKey: currentTrack?.id ?? "np"
            )

            if isSplit {
                LinearGradient(
                    colors: [.black.opacity(0.05), .black.opacity(0.34)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .ignoresSafeArea()
            }
        }

    }


    private func portraitLayout(size: CGSize, compact: Bool) -> some View {
        let widthBound = max(140, size.width - (layout.metrics.screenPadding * 2 + 16))
        let heightFraction: CGFloat = compact ? 0.33 : 0.40
        let artMax = min(layout.metrics.heroArtworkSize * (compact ? 1.06 : 1.22), min(widthBound, size.height * heightFraction))
        let accent = stageAccent

        return VStack(spacing: compact ? 8 : 12) {
            topBar

            Group {
                if showLyrics {
                    lyricsStage(compact: compact)
                } else {
                    artworkStage(maxDimension: max(150, artMax))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: compact ? 8 : 12) {
                trackInfoRow(compact: compact)
                badgesRow
                    .padding(.horizontal, layout.metrics.screenPadding)
                progressBar(accent: accent)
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
                VStack(spacing: 8) {
                    if showLyrics {
                        lyricsStage(compact: true)
                            .frame(maxHeight: .infinity)
                    } else {
                        artworkStage(maxDimension: artMax)
                    }
                }
                .frame(width: leftWidth)
                .frame(maxHeight: .infinity)

                VStack(spacing: compact ? 8 : 12) {
                    Spacer(minLength: 0)
                    trackInfoRow(compact: compact)
                    badgesRow
                    progressBar(accent: accent)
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


    private var topBar: some View {
        let variant = glassVariant
        return RealGlassContainer(spacing: 16) {
            HStack(spacing: 6) {
                HStack {
                    Button {
                        appModel.isNowPlayingPresented = false
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .realLiquidGlass(in: Circle(), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                            .realGlassEffectID("topDismiss", in: deckMorphNS)
                            .contentShape(Circle())
                    }
                    .pressScaleFeedback(scale: 0.90)
                    .accessibilityLabel("Collapse Now Playing")
                    Spacer(minLength: 0)
                }
                .frame(width: 92, alignment: .leading)

                VStack(spacing: 2) {
                    Text("PLAYING FROM")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.72))
                    Text(playbackState.queue.sourceLabel.uppercased())
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(0)

                HStack(spacing: 6) {
                    AirPlayRouteButton(tintColor: .white, activeTintColor: UIColor(stageAccent))
                        .frame(width: 44, height: 44)
                        .realLiquidGlass(in: Circle(), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                        .realGlassEffectID("topRoute", in: deckMorphNS)
                        .contentShape(Circle())
                        .accessibilityLabel("AirPlay & Output Route")

                Menu {
                Button {
                    showEqualizerSheet = true
                } label: {
                    Label("Studio (EQ · DSP · Haptics)", systemImage: "slider.horizontal.3")
                }

                Button {
                    showQueueSheet = true
                } label: {
                    Label("Up Next Queue", systemImage: "list.bullet")
                }

                if let track = currentTrack {
                    Button {
                        appModel.openArtist(for: track)
                    } label: {
                        Label("View Artist", systemImage: "person.crop.circle")
                    }

                    Button {
                        showTagEditorSheet = true
                    } label: {
                        Label("Edit Audio Tags", systemImage: "tag")
                    }

                    Button {
                        showShareCardSheet = true
                    } label: {
                        Label("Share Lyric Card", systemImage: "quote.bubble")
                    }

                    downloadMenuItems
                }

                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button {
                            appModel.updateEffects { $0.rate = Float(rate) }
                        } label: {
                            if abs(appModel.playback.audioEngine.effects.rate - Float(rate)) < 0.01 {
                                Label(speedLabel(rate), systemImage: "checkmark")
                            } else {
                                Text(speedLabel(rate))
                            }
                        }
                    }
                } label: {
                    Label("Playback Speed", systemImage: "speedometer")
                }

                Button {
                    showListenTogetherSheet = true
                } label: {
                    Label("Listen Together (Jam)", systemImage: "person.2.wave.2")
                }

                Button {
                    showStandBySheet = true
                } label: {
                    Label("StandBy Clock & Lyrics", systemImage: "clock")
                }

                Menu("Sleep Timer") {
                    Button("Off") { appModel.playback.clearSleepTimer() }
                    Button {
                        appModel.playback.setSleepTimerAtEndOfTrack()
                    } label: {
                        Label(
                            "End of Track",
                            systemImage: appModel.playback.state.sleepTimerEndOfTrack ? "checkmark" : "music.note"
                        )
                    }
                    Divider()
                    Button("15 Minutes") { appModel.playback.setSleepTimer(seconds: 900) }
                    Button("30 Minutes") { appModel.playback.setSleepTimer(seconds: 1800) }
                    Button("45 Minutes") { appModel.playback.setSleepTimer(seconds: 2700) }
                    Button("60 Minutes") { appModel.playback.setSleepTimer(seconds: 3600) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .realLiquidGlass(in: Circle(), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                    .realGlassEffectID("topMenu", in: deckMorphNS)
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel("More Options")
                }
                .frame(width: 96, alignment: .trailing)
            }
            .padding(.horizontal, max(layout.metrics.screenPadding, 14))
        }
    }


    private func artworkStage(maxDimension: CGFloat) -> some View {
        let isPlaying = playbackState.isPlaying
        let pulseScale: CGFloat = (isPlaying && !reduceMotion) ? 1.012 : 1.0
        let canvasState = appModel.playback.canvasState
        let showsCanvas = canvasState.isEnabled && canvasState.current != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let shape = RoundedRectangle(cornerRadius: LastWaveRadius.artworkHero, style: .continuous)

        return ZStack {
            ArtworkImage(
                url: currentTrack?.artworkUrl,
                cornerRadius: LastWaveRadius.artworkHero,
                symbol: "music.note",
                size: maxDimension
            )
            if showsCanvas, let canvas = canvasState.current {
                CanvasVideoView(url: canvas.localSquareVideoURL ?? canvas.videoURL, isEnabled: canvasState.isEnabled, fallbackURL: canvas.fallbackURL)
                    .frame(width: maxDimension, height: maxDimension)
                    .clipShape(shape)
                    .transition(.opacity)
            }
        }
        .frame(width: maxDimension, height: maxDimension)
        .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: showsCanvas)
        .matchedGeometryEffect(id: "playerArtwork", in: namespace)
        .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.85))
        .shadow(color: .black.opacity(0.50), radius: 30, x: 0, y: 18)
        .shadow(color: stageAccent.opacity(isPlaying ? 0.30 : 0.10), radius: 36, x: 0, y: 10)
        .scaleEffect(pulseScale)
        .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: isPlaying)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, layout.metrics.screenPadding)
        .contentShape(Rectangle())
        .overlay { doubleTapSeekOverlay }
        .overlay { seekFlashOverlay }
        .gesture(artworkSwipeSkipGesture)
    }

    private func lyricsStage(compact: Bool) -> some View {
        LyricsView(isExpanded: true) {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                showLyrics = false
            }
        }
        .padding(compact ? 8 : 12)
        .background(
            RoundedRectangle(cornerRadius: LastWaveRadius.hero, style: .continuous)
                .fill(theme.surface.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: LastWaveRadius.hero, style: .continuous)
                .strokeBorder(theme.hairlineBorder, lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.35), radius: 22, x: 0, y: 12)
        .padding(.horizontal, layout.metrics.screenPadding)
    }

    private var doubleTapSeekOverlay: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { triggerDoubleTapSeek(deltaMs: -10_000) }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { triggerDoubleTapSeek(deltaMs: 10_000) }
        }
    }

    private var artworkSwipeSkipGesture: some Gesture {
        DragGesture(minimumDistance: 34)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if value.translation.width < -65 {
                    skipPulse += 1
                    Task { await appModel.playback.skipNext() }
                } else if value.translation.width > 65 {
                    skipPulse += 1
                    Task { await appModel.playback.skipPrevious() }
                }
            }
    }

    private func triggerDoubleTapSeek(deltaMs: Int64) {
        let duration = playbackState.durationMs
        let raw = playbackState.positionMs + deltaMs
        let target = duration > 0 ? max(0, min(duration, raw)) : max(0, raw)
        Task { @MainActor in
            await appModel.playback.seek(toMs: target)
        }
        seekFlashIsForward = deltaMs >= 0
        withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.8)) {
            seekFlashText = deltaMs >= 0 ? "+10s" : "-10s"
        }
        seekFlashTask?.cancel()
        seekFlashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                seekFlashText = nil
            }
        }
    }

    @ViewBuilder
    private var seekFlashOverlay: some View {
        if let text = seekFlashText {
            HStack {
                if seekFlashIsForward { Spacer() }
                VStack(spacing: 4) {
                    Image(systemName: seekFlashIsForward ? "goforward.10" : "gobackward.10")
                        .font(.title2.weight(.bold))
                    Text(text)
                        .font(.caption.weight(.bold).monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                )
                .padding(.horizontal, 36)
                if !seekFlashIsForward { Spacer() }
            }
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .scale(scale: 0.88)))
        }
    }


    private func trackInfoRow(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(currentTrack?.title ?? "Not Playing")
                    .font(compact ? .title3.weight(.bold) : .title2.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                if let track = currentTrack {
                    Button {
                        appModel.openArtist(for: track)
                    } label: {
                        HStack(spacing: 4) {
                            Text(track.artist)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.50))
                        }
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .pressScaleFeedback(scale: 0.97)
                    .accessibilityLabel("View artist \(track.artist)")
                } else {
                    Text("Pick a song to start listening")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let track = currentTrack {
                let isFavorite = appModel.isFavorite(trackId: track.id)
                Button {
                    favoritePulse += 1
                    Task { await appModel.toggleFavorite(for: track) }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.title2)
                        .foregroundStyle(isFavorite ? stageAccent : .white)
                        .symbolEffect(.bounce, value: reduceMotion ? false : isFavorite)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.88)
                .accessibilityLabel(isFavorite ? "Remove from Favorites" : "Add to Favorites")
            }
        }
        .padding(.horizontal, layout.metrics.screenPadding)
    }

    private var badgesRow: some View {
        ScrollView(.horizontal) {
            RealGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                if let specs = playbackState.audioSpecs {
                    let label = specs.isHiRes
                        ? "Hi-Res DAC (\(Int(specs.outputSampleRateHz / 1000))kHz)"
                        : (specs.isLossless ? "Lossless FLAC" : specs.sourceName)
                    stageCapsuleLabel(
                        label,
                        symbol: specs.isHiRes ? "waveform.badge.magnifyingglass" : "bolt.horizontal.fill",
                        isActive: specs.isHiRes || specs.isLossless
                    )
                } else if let quality = playbackState.playingQualityTier {
                    stageCapsuleLabel(quality.displayName, symbol: "waveform", isActive: true)
                }

                if appModel.playback.hapticsEngine.state.config.enabled {
                    Button {
                        appModel.playback.hapticsEngine.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            PlayingBarsView(
                                isAnimating: playbackState.isPlaying && appModel.playback.hapticsEngine.state.isActive,
                                color: .white,
                                barCount: 3
                            )
                            Text("Haptics")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 36)
                        .realLiquidGlass(
                            in: Capsule(style: .continuous),
                            variant: glassVariant,
                            tint: stageAccent,
                            tintOpacity: 0.36,
                            interactive: true,
                            fallbackColor: stageAccent.opacity(0.38)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.65)
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .accessibilityLabel("Music Haptics")
                }

                if currentTrack != nil {
                    Button {
                        canvasPulse += 1
                        appModel.playback.toggleCanvas()
                    } label: {
                        stageCapsuleLabel(
                            "Canvas",
                            symbol: appModel.playback.canvasState.isEnabled ? "play.rectangle.fill" : "play.rectangle",
                            isActive: appModel.playback.canvasState.isEnabled
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .accessibilityLabel("Canvas Video")
                    .accessibilityValue(appModel.playback.canvasState.isEnabled ? "On" : "Off")
                }

                let rate = Double(appModel.playback.audioEngine.effects.rate)
                let speedModified = abs(rate - 1.0) > 0.01
                Menu {
                    ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { option in
                        Button {
                            appModel.updateEffects { $0.rate = Float(option) }
                        } label: {
                            if abs(rate - option) < 0.01 {
                                Label(speedLabel(option), systemImage: "checkmark")
                            } else {
                                Text(speedLabel(option))
                            }
                        }
                    }
                } label: {
                    stageCapsuleLabel(
                        speedModified ? speedLabel(rate) : "1×",
                        symbol: "speedometer",
                        isActive: speedModified
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel("Playback Speed")
                .accessibilityValue(speedLabel(rate))

                if playbackState.automixTelemetry.isBlending {
                    stageCapsuleLabel(
                        "Automix · \(playbackState.automixTelemetry.phaseLabel)",
                        symbol: "arrow.triangle.2.circlepath",
                        isActive: true
                    )
                }

                if playbackState.sleepTimerEndOfTrack {
                    Button {
                        showQueueSheet = true
                    } label: {
                        stageCapsuleLabel("Sleep · End of Track", symbol: "timer", isActive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sleep timer active: end of track")
                } else if let remaining = playbackState.sleepTimerRemainingSeconds {
                    Button {
                        showQueueSheet = true
                    } label: {
                        stageCapsuleLabel("Sleep · \(formatSleepCountdown(remaining))", symbol: "timer", isActive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sleep timer active: \(formatSleepCountdown(remaining)) remaining")
                }
            }
            .padding(.vertical, 2)
            }
        }
        .scrollIndicators(.hidden)
    }


    @ViewBuilder
    private var downloadMenuItems: some View {
        if let track = currentTrack {
            let isDownloaded = appModel.downloads.contains(where: { $0.id == track.id })
            let status = appModel.downloadManager.statusByTrackId[track.id]
            switch status {
            case .some(.queued), .some(.downloading), .some(.tagging):
                Button {
                    appModel.downloadManager.cancel(trackId: track.id)
                } label: {
                    Label("Cancel Download", systemImage: "xmark.circle")
                }
            case .some(.failed):
                Button {
                    appModel.downloadTrack(track)
                } label: {
                    Label("Retry Download", systemImage: "arrow.clockwise.circle")
                }
            case .some(.completed):
                Button {
                    Task { await appModel.removeDownload(track) }
                } label: {
                    Label("Remove Download", systemImage: "trash")
                }
            case .none:
                if isDownloaded {
                    Button {
                        Task { await appModel.removeDownload(track) }
                    } label: {
                        Label("Remove Download", systemImage: "trash")
                    }
                } else {
                    Button {
                        appModel.downloadTrack(track)
                    } label: {
                        Label("Download for Offline", systemImage: "arrow.down.circle")
                    }
                }
            }
        }
    }

    private func speedLabel(_ rate: Double) -> String {
        switch rate {
        case 0.75: return "0.75×"
        case 1.0: return "1×"
        case 1.25: return "1.25×"
        case 1.5: return "1.5×"
        case 2.0: return "2×"
        default: return String(format: "%.2fx", rate)
        }
    }

    private func formatSleepCountdown(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }

    private func stageCapsuleLabel(_ title: String, symbol: String, isActive: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.92))
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .frame(minHeight: 34)
        .realLiquidGlass(
            in: Capsule(style: .continuous),
            variant: glassVariant,
            tint: isActive ? stageAccent : nil,
            tintOpacity: isActive ? 0.36 : 0.16,
            interactive: true,
            fallbackColor: isActive ? stageAccent.opacity(0.38) : Color.white.opacity(0.14)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(isActive ? Color.white.opacity(0.28) : Color.white.opacity(0.14), lineWidth: 0.65)
        )
    }


    private func progressBar(accent: Color) -> some View {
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
                let filledWidth = width * CGFloat(fraction)
                let thumbX = max(0, min(width - thumbDiameter, filledWidth - thumbDiameter / 2))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: trackHeight)
                    Capsule()
                        .fill(LinearGradient(colors: [accent, theme.accentSecondary], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(fraction > 0 ? trackHeight : 0, filledWidth), height: trackHeight)
                    Circle()
                        .fill(Color.white)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: Color.white.opacity(isScrubbing ? 0.72 : 0.42), radius: isScrubbing ? 8 : 4, x: 0, y: 0)
                        .shadow(color: .black.opacity(0.35), radius: 3, x: 0, y: 1)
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
            .accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(formatTime(elapsed)) of \(formatTime(playbackState.durationMs))")
            .accessibilityAdjustableAction { direction in
                let delta: Int64
                switch direction {
                case .increment: delta = 10_000
                case .decrement: delta = -10_000
                @unknown default: delta = 0
                }
                let raw = playbackState.positionMs + delta
                let target = playbackState.durationMs > 0
                    ? max(0, min(playbackState.durationMs, raw))
                    : max(0, raw)
                Task { @MainActor in
                    await appModel.playback.seek(toMs: target)
                }
            }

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
        let playGradient = LinearGradient(
            colors: [accent, accent.mixed(with: theme.accentSecondary, fraction: 0.30)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        return HStack(spacing: 0) {
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Image(systemName: playbackState.queue.shuffleEnabled ? "shuffle.circle.fill" : "shuffle")
                    .font(.title3)
                    .foregroundStyle(playbackState.queue.shuffleEnabled ? accent : .white.opacity(0.76))
                    .symbolEffect(.bounce, value: reduceMotion ? false : playbackState.queue.shuffleEnabled)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Shuffle")
            .accessibilityValue(playbackState.queue.shuffleEnabled ? "On" : "Off")

            Spacer(minLength: 4)

            Button {
                skipPulse += 1
                Task { await appModel.playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(compact ? .title2 : .title)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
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
                        .font(.system(size: playGlyph, weight: .bold))
                        .foregroundStyle(accent.contrastingForeground)
                        .offset(x: playbackState.isPlaying ? 0 : 2)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .opacity(playbackState.isBuffering ? 0.22 : 1.0)
                    if playbackState.isBuffering {
                        ProgressView()
                            .tint(accent.contrastingForeground)
                            .scaleEffect(compact ? 1.0 : 1.12)
                    }
                }
                .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: playbackState.isPlaying)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: playbackState.isBuffering)
                .frame(width: playSize, height: playSize)
                .background(playGradient, in: Circle())
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.45), .white.opacity(0.12), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
                .shadow(color: accent.opacity(playbackState.isPlaying ? 0.45 : 0.24), radius: 18, x: 0, y: 7)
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
                    .contentShape(Rectangle())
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
                    .symbolEffect(.bounce, value: reduceMotion ? "" : playbackState.queue.repeatMode.rawValue)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Repeat")
            .accessibilityValue(playbackState.queue.repeatMode == .off ? "Off" : (playbackState.queue.repeatMode == .all ? "All" : "One"))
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
                                utilityCircleLabel(
                                    symbol: canvasOn ? "play.rectangle.fill" : "play.rectangle",
                                    isActive: canvasOn,
                                    accent: accent,
                                    variant: variant
                                )
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("utilCanvas", in: deckMorphNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Canvas Video")
                            .accessibilityValue(canvasOn ? "On" : "Off")

                            Button {
                                appModel.playback.hapticsEngine.toggle()
                            } label: {
                                utilityCircleLabel(
                                    symbol: "waveform.path.ecg",
                                    isActive: hapticsOn,
                                    accent: accent,
                                    variant: variant
                                )
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("utilHaptics", in: deckMorphNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Music Haptics")
                            .accessibilityValue(hapticsOn ? "On" : "Off")

                            Button {
                                appModel.playback.cyclePlaybackSpeed()
                            } label: {
                                Text(speedActive ? String(format: "%.2gx", currentSpeed) : "1x")
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(speedActive ? accent : .white)
                                    .frame(width: 44, height: 44)
                                    .realLiquidGlass(
                                        in: Circle(),
                                        variant: variant,
                                        tint: speedActive ? accent : nil,
                                        tintOpacity: 0.24,
                                        interactive: true,
                                        fallbackColor: (speedActive ? accent : Color.white).opacity(speedActive ? 0.24 : 0.14)
                                    )
                                    .contentShape(Circle())
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("utilSpeed", in: deckMorphNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Cycle Playback Speed")
                            .accessibilityValue(speedLabel(Double(currentSpeed)))

                            Button {
                                appModel.playback.cycleSleepTimer()
                            } label: {
                                utilityCircleLabel(
                                    symbol: sleepActive ? "moon.zzz.fill" : "moon.zzz",
                                    isActive: sleepActive,
                                    accent: accent,
                                    variant: variant
                                )
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .contextMenu {
                                Button("Off") { appModel.playback.clearSleepTimer() }
                                Button("End of Track") { appModel.playback.setSleepTimerAtEndOfTrack() }
                                Button("15 Minutes") { appModel.playback.setSleepTimer(seconds: 900) }
                                Button("30 Minutes") { appModel.playback.setSleepTimer(seconds: 1800) }
                                Button("60 Minutes") { appModel.playback.setSleepTimer(seconds: 3600) }
                            }
                            .realGlassEffectID("utilSleep", in: deckMorphNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("Cycle Sleep Timer")

                            Button {
                                showStandBySheet = true
                            } label: {
                                utilityCircleLabel(
                                    symbol: "clock",
                                    isActive: false,
                                    accent: accent,
                                    variant: variant
                                )
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .realGlassEffectID("utilStandBy", in: deckMorphNS)
                            .realGlassTransitionMaterialize()
                            .accessibilityLabel("StandBy Clock and Lyrics")

                            if currentTrack != nil {
                                Button {
                                    showShareCardSheet = true
                                } label: {
                                    utilityCircleLabel(
                                        symbol: "quote.bubble",
                                        isActive: false,
                                        accent: accent,
                                        variant: variant
                                    )
                                }
                                .pressScaleFeedback(scale: 0.90)
                                .zoomTransitionSource(id: "share", in: sheetZoomNS)
                                .realGlassEffectID("utilShare", in: deckMorphNS)
                                .realGlassTransitionMaterialize()
                                .accessibilityLabel("Share Lyric Card")
                            }

                            Button {
                                showListenTogetherSheet = true
                            } label: {
                                utilityCircleLabel(
                                    symbol: "person.2.wave.2",
                                    isActive: false,
                                    accent: accent,
                                    variant: variant
                                )
                            }
                            .pressScaleFeedback(scale: 0.90)
                            .zoomTransitionSource(id: "jam", in: sheetZoomNS)
                            .realGlassEffectID("utilJam", in: deckMorphNS)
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
                        deckLabel("Lyrics", symbol: showLyrics ? "quote.bubble.fill" : "quote.bubble", isActive: showLyrics, accent: accent, variant: variant)
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .realGlassEffectID("deckLyrics", in: deckMorphNS)
                    .accessibilityLabel("Synced Lyrics")
                    .accessibilityValue(showLyrics ? "Shown" : "Hidden")

                    Button {
                        showEqualizerSheet = true
                    } label: {
                        deckLabel("Studio", symbol: "slider.vertical.3", isActive: false, accent: accent, variant: variant)
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .zoomTransitionSource(id: "studio", in: sheetZoomNS)
                    .realGlassEffectID("deckStudio", in: deckMorphNS)
                    .accessibilityLabel("Audio Studio")

                    Button {
                        showQueueSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "list.bullet")
                            Text(queueCount > 1 ? "Queue · \(queueCount)" : "Queue")
                                .monospacedDigit()
                        }
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .realLiquidGlass(in: Capsule(style: .continuous), variant: variant, interactive: true, fallbackColor: Color.white.opacity(0.14))
                        .contentShape(Capsule(style: .continuous))
                    }
                    .pressScaleFeedback(scale: 0.94)
                    .zoomTransitionSource(id: "queue", in: sheetZoomNS)
                    .realGlassEffectID("deckQueue", in: deckMorphNS)
                    .accessibilityLabel("Playback Queue")
                    .accessibilityValue("\(queueCount) tracks")

                    Button {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            isUtilityExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isUtilityExpanded ? "xmark" : "ellipsis")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(isUtilityExpanded ? accent : .white)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .frame(width: 44, height: 44)
                            .realLiquidGlass(
                                in: Circle(),
                                variant: variant,
                                tint: isUtilityExpanded ? accent : nil,
                                tintOpacity: 0.22,
                                interactive: true,
                                fallbackColor: Color.white.opacity(0.14)
                            )
                            .contentShape(Circle())
                    }
                    .pressScaleFeedback(scale: 0.90)
                    .realGlassEffectID("deckToggle", in: deckMorphNS)
                    .accessibilityLabel(isUtilityExpanded ? "Hide Quick Tools" : "More Player Tools")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func deckLabel(_ title: String, symbol: String, isActive: Bool, accent: Color, variant: GlassStyleVariant) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.84)
            .foregroundStyle(isActive ? accent : .white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .realLiquidGlass(
                in: Capsule(style: .continuous),
                variant: variant,
                tint: isActive ? accent : nil,
                tintOpacity: 0.24,
                interactive: true,
                fallbackColor: (isActive ? accent : Color.white).opacity(isActive ? 0.24 : 0.14)
            )
            .contentShape(Capsule(style: .continuous))
    }

    private func utilityCircleLabel(symbol: String, isActive: Bool, accent: Color, variant: GlassStyleVariant) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isActive ? accent : .white)
            .frame(width: 44, height: 44)
            .realLiquidGlass(
                in: Circle(),
                variant: variant,
                tint: isActive ? accent : nil,
                tintOpacity: 0.24,
                interactive: true,
                fallbackColor: (isActive ? accent : Color.white).opacity(isActive ? 0.24 : 0.14)
            )
            .contentShape(Circle())
    }


    private func formatTime(_ ms: Int64) -> String {
        let totalSeconds = max(0, ms / 1000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}


struct ShareLyricCardSheet: View {
    let track: PlayableTrack

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var selectedLineIndex: Int = 0
    @State private var quoteLineCount: Int = 2
    @State private var selectedPalette: LastWavePalette = .cobalt
    @State private var showTranslation: Bool = true
    @State private var cardArtwork: UIImage?
    @State private var renderedImage: UIImage?

    private var lines: [LyricLine] {
        appModel.playback.lyricsState.current?.lines ?? []
    }

    private var selectedIndices: [Int] {
        guard !lines.isEmpty else { return [] }
        let start = max(0, min(selectedLineIndex, lines.count - 1))
        let count = max(1, min(6, quoteLineCount))
        let end = min(lines.count, start + count)
        return Array(start..<end)
    }

    private var sharePayload: LyricShareCardPayload {
        LyricShareCardPayload.make(
            track: track,
            lyrics: lines,
            selectedIndices: selectedIndices,
            positionMs: appModel.playback.state.positionMs
        )
    }

    var body: some View {
        let payload = sharePayload

        ZStack {
            AppBackdrop()

            VStack(spacing: 0) {
                SheetHeader(
                    title: "Share Lyric Card",
                    subtitle: payload.trackTitle,
                    onDismiss: { dismiss() }
                )

                if lines.isEmpty {
                    EmptyStateCard(
                        symbol: "quote.bubble",
                        title: "No Synced Lyrics",
                        message: "Play a song with synced lyrics to generate shareable quote cards."
                    )
                    .padding(24)
                } else {
                    ScrollView {
                        VStack(spacing: 18) {
                            cardPreview
                                .padding(.top, 10)
                            lineSelectorCard
                            styleOptionsCard

                            if let renderedImage {
                                ShareLink(
                                    item: Image(uiImage: renderedImage),
                                    preview: SharePreview("\(payload.trackTitle) — LastWave", image: Image(uiImage: renderedImage))
                                ) {
                                    Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                }
                                .buttonStyle(ProminentButtonStyle())
                            }

                            HStack(spacing: 10) {
                                ShareLink(item: payload.plainTextSummary) {
                                    Label("Share Text", systemImage: "text.quote")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))

                                Button {
                                    UIPasteboard.general.string = payload.plainTextSummary
                                    appModel.showToast("Lyric quote copied")
                                } label: {
                                    Label("Copy Quote", systemImage: "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
                            }
                        }
                        .padding(20)
                    }
                }
            }
        }
        .task(id: payload.localArtworkPath ?? payload.artworkURLString) {
            if let path = payload.localArtworkPath, !path.isEmpty, let local = UIImage(contentsOfFile: path) {
                cardArtwork = local
            } else if let raw = payload.artworkURLString, let url = URL(string: raw) {
                cardArtwork = await ArtworkImageCache.shared.load(url)
            } else {
                cardArtwork = nil
            }
            renderCard()
        }
        .onAppear {
            if let activeIndex = appModel.playback.lyricsState.activeLineIndex, lines.indices.contains(activeIndex) {
                selectedLineIndex = activeIndex
            }
            renderCard()
        }
        .onChange(of: selectedLineIndex) { _, _ in renderCard() }
        .onChange(of: quoteLineCount) { _, _ in renderCard() }
        .onChange(of: selectedPalette) { _, _ in renderCard() }
        .onChange(of: showTranslation) { _, _ in renderCard() }
        .onChange(of: lines.count) { _, count in
            selectedLineIndex = count > 0 ? max(0, min(selectedLineIndex, count - 1)) : 0
            renderCard()
        }
    }

    private var selectedSubtitleText: String? {
        guard showTranslation else { return nil }
        let parts = selectedIndices.compactMap { idx -> String? in
            guard lines.indices.contains(idx) else { return nil }
            let sub = lines[idx].translatedText ?? lines[idx].romanizedText
            guard let sub, !sub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return sub
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private var cardPreview: some View {
        ZStack {
            if let renderedImage {
                Image(uiImage: renderedImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 10)
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(theme.surfaceTint)
                    .frame(height: 380)
                    .overlay(ProgressView().tint(theme.accent))
            }
        }
        .frame(maxHeight: 420)
    }

    private var lineSelectorCard: some View {
        let payload = sharePayload
        return SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Select Lyric Quote")
                        .font(.system(.subheadline, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    Text("\(selectedLineIndex + 1) of \(lines.count)")
                        .font(.system(.caption, weight: .medium).monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }

                HStack(spacing: 12) {
                    Button {
                        if selectedLineIndex > 0 { selectedLineIndex -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
                    .disabled(selectedLineIndex <= 0)
                    .accessibilityLabel("Previous lyric line")

                    Text(payload.lines.joined(separator: "\n"))
                        .font(.system(.body, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(4)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    Button {
                        if selectedLineIndex + 1 < lines.count { selectedLineIndex += 1 }
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
                    .disabled(selectedLineIndex + 1 >= lines.count)
                    .accessibilityLabel("Next lyric line")
                }

                Stepper(value: $quoteLineCount, in: 1...6) {
                    Text("Lines included: \(quoteLineCount)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }
        }
    }

    private var styleOptionsCard: some View {
        SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Color Palette")
                    .font(.system(.subheadline, weight: .bold))
                    .foregroundStyle(theme.primaryText)

                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(LastWavePalette.allCases) { palette in
                            Button {
                                selectedPalette = palette
                            } label: {
                                Circle()
                                    .fill(LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white.opacity(selectedPalette == palette ? 0.95 : 0.22), lineWidth: selectedPalette == palette ? 2.5 : 1)
                                    )
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Circle())
                            }
                            .pressScaleFeedback(scale: 0.92)
                            .accessibilityLabel(palette.name)
                            .accessibilityAddTraits(selectedPalette == palette ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)

                Divider().overlay(theme.hairline)

                ToggleRow(
                    title: "Include Translation / Romanization",
                    subtitle: "Show subtitle line when available",
                    systemImage: "translate",
                    tint: theme.accent,
                    isOn: $showTranslation
                )
            }
        }
    }

    @MainActor
    private func renderCard() {
        let payload = sharePayload
        guard !payload.lines.isEmpty else { return }

        let cardView = LyricQuoteCardView(
            payload: payload,
            subtitleText: selectedSubtitleText,
            artworkImage: cardArtwork,
            colors: selectedPalette.colors
        )

        let renderer = ImageRenderer(content: cardView.frame(width: 1080, height: 1350))
        renderer.scale = 1.0

        if let image = renderer.uiImage {
            self.renderedImage = image
        }
    }
}

private struct LyricQuoteCardView: View {
    let payload: LyricShareCardPayload
    let subtitleText: String?
    let artworkImage: UIImage?
    let colors: [Color]

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 32) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.white)
                    Text("LastWave")
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Lossless Hi-Fi")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(.white.opacity(0.2)))
                }

                Spacer()

                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 48, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))

                    Text(payload.lines.joined(separator: "\n"))
                        .font(.system(size: payload.lines.count > 3 ? 40 : 48, weight: .heavy))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 12)
                        .fixedSize(horizontal: false, vertical: true)

                    if let subtitleText, !subtitleText.isEmpty {
                        Text(subtitleText)
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .italic()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer()

                HStack(spacing: 20) {
                    if let artworkImage {
                        Image(uiImage: artworkImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(payload.trackTitle)
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(payload.artist)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(24)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.white.opacity(0.18))
                )
            }
            .padding(60)
        }
        .frame(width: 1080, height: 1350)
    }
}

@MainActor
private struct AirPlayRouteButton: UIViewRepresentable {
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
        uiView.tintAdjustmentMode = .normal
    }
}
