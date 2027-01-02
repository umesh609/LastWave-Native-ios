import AVKit
import SwiftUI
import UIKit


struct EeveePlayerView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var eeveeGlassNS

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var isCanvasReady = false
    @State private var showFullLyrics = false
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
    @State private var isSplitStage = false

    private var colors: EeveeColors { EeveeColors(theme: theme) }
    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }
    private var albumTint: Color { colors.albumTint(from: appModel.artworkMeshColors) ?? colors.spotifyGreen }

    var body: some View {
        let canvas = appModel.playback.canvasState.current
        let canvasOn = appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let tallCandidate = canvas?.localTallVideoURL ?? canvas?.tallURL
        let useTallCanvas = canvasOn && tallCandidate != nil

        let showTallStage = useTallCanvas && !isSplitStage && !showFullLyrics

        ZStack {
            ZStack {
                EeveeCoverBackdrop(artworkUrl: currentTrack?.artworkUrl)

                if showTallStage, let tallURL = tallCandidate {
                    CanvasVideoView(
                        url: tallURL,
                        isEnabled: canvasOn,
                        fallbackURL: canvas?.fallbackURL ?? canvas?.videoURL
                    ) {
                        withAnimation(.easeIn(duration: 0.4)) { isCanvasReady = true }
                    }
                    .opacity(isCanvasReady ? 1 : 0)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.42), location: 0),
                                .init(color: .black.opacity(0.05), location: 0.30),
                                .init(color: .black.opacity(0.48), location: 0.65),
                                .init(color: .black.opacity(0.95), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .allowsHitTesting(false)
                }
            }
            .ignoresSafeArea(.all)

            GeometryReader { geo in
                let isSplit = geo.size.width > geo.size.height && (sizeClass == .regular || geo.size.width >= 540)
                let isCompact = geo.size.height < 640
                let showTallBackdrop = useTallCanvas && !isSplit && !showFullLyrics

                Group {
                    if showFullLyrics {
                        fullLyricsOverlay
                    } else if isSplit {
                        splitBody(size: geo.size, compact: isCompact, useTallCanvas: useTallCanvas)
                    } else {
                        portraitBody(size: geo.size, compact: isCompact, showTallBackdrop: showTallBackdrop)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .onChange(of: isSplit, initial: true) { _, val in
                    if isSplitStage != val { isSplitStage = val }
                }
            }
        }
        .foregroundStyle(.white)
        .presentationBackground(.clear)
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
            if let track = currentTrack { ShareLyricCardSheet(track: track) }
        }
        .fullScreenCover(isPresented: $showStandBySheet) {
            StandByLyricView()
        }
        .sheet(isPresented: $showListenTogetherSheet) {
            NavigationStack { ListenTogetherView() }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.success, trigger: favPulse)
        .sensoryFeedback(.selection, trigger: canvasPulse)
    }


    private func portraitBody(size: CGSize, compact: Bool, showTallBackdrop: Bool) -> some View {
        let horizontalPad: CGFloat = 20
        let artMax = min(size.width - horizontalPad * 2, isCompactHeight(size) ? 236 : 344)

        return ScrollView {
            VStack(spacing: compact ? 12 : 18) {
                topBar

                let tallActive = showTallBackdrop && ((appModel.playback.canvasState.current?.localTallVideoURL ?? appModel.playback.canvasState.current?.tallURL) != nil)
                if !(tallActive && isCanvasReady) {
                    artworkHero(side: max(180, artMax), allowCanvas: !tallActive)
                } else {
                    Spacer(minLength: max(120, artMax * 0.65))
                }

                titleAndLikeRow
                scrubberRow
                transportRow(compact: compact)
                utilityRow

                lyricsCard
                    .padding(.top, 4)
            }
            .padding(.horizontal, horizontalPad)
            .padding(.top, 6)
            .padding(.bottom, 38)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge(.bottom)
    }

    private func isCompactHeight(_ size: CGSize) -> Bool {
        size.height < 700
    }

    private func splitBody(size: CGSize, compact: Bool, useTallCanvas: Bool) -> some View {
        let side = min(size.height - 130, min(size.width * 0.40, 340))
        return VStack(spacing: 8) {
            topBar.padding(.horizontal, 20)
            HStack(spacing: 24) {
                artworkHero(side: max(160, side))
                    .frame(maxWidth: side + 20)

                ScrollView {
                    VStack(spacing: 14) {
                        titleAndLikeRow
                        scrubberRow
                        transportRow(compact: compact)
                        utilityRow
                        lyricsCard
                    }
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.hidden)
                .softScrollEdge(.bottom)
                .frame(maxWidth: 420)
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)
        }
        .padding(.top, 4)
    }


    private var fullLyricsOverlay: some View {
        VStack(spacing: 0) {
            topBar.padding(.horizontal, 20)
            LyricsView(isExpanded: true) {
                withAnimation(reduceMotion ? nil : .snappy) { showFullLyrics = false }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .eeveeLiquidGlass(in: RoundedRectangle(cornerRadius: 0), albumTint: albumTint, interactive: false, fallback: Color.black.opacity(0.82))
        .ignoresSafeArea(edges: .bottom)
    }


    private var topBarGlassVariant: GlassStyleVariant {
        let canvas = appModel.playback.canvasState.current
        let canvasOn = appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        return (canvasOn && (canvas?.localTallVideoURL ?? canvas?.tallURL) != nil) ? .clear : .regular
    }

    private var topBar: some View {
        let variant = topBarGlassVariant
        return RealGlassContainer(spacing: 14) {
            HStack(spacing: 8) {
                Button {
                    appModel.isNowPlayingPresented = false
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .eeveeLiquidGlass(in: Circle(), albumTint: albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                        .realGlassEffectID("eeveeDismiss", in: eeveeGlassNS)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Collapse Now Playing")

                Spacer(minLength: 4)

                VStack(spacing: 1) {
                    Text("PLAYING FROM LIBRARY")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.9)
                        .foregroundStyle(.white.opacity(0.65))
                    Text(playbackState.queue.sourceLabel)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let track = currentTrack {
                    Menu {
                        Button {
                            canvasPulse += 1
                            appModel.playback.toggleCanvas()
                        } label: {
                            Label(appModel.playback.canvasState.isEnabled ? "Disable Canvas" : "Enable Canvas", systemImage: "play.rectangle")
                        }
                        Button { appModel.openArtist(for: track) } label: { Label("View Artist", systemImage: "person.crop.circle") }
                        Button { showEqualizerSheet = true } label: { Label("Equalizer", systemImage: "slider.vertical.3") }
                        Button { showQueueSheet = true } label: { Label("Queue", systemImage: "list.bullet") }
                        Button { showListenTogetherSheet = true } label: { Label("Listen Together", systemImage: "person.2.wave.2") }
                        Button { appModel.playback.cyclePlaybackSpeed() } label: { Label("Cycle Speed", systemImage: "speedometer") }
                        Button { appModel.playback.cycleSleepTimer() } label: { Label("Cycle Sleep Timer", systemImage: "moon.zzz") }
                        Button { showStandBySheet = true } label: { Label("StandBy Clock & Lyrics", systemImage: "clock") }
                        Button { showShareCardSheet = true } label: { Label("Share Lyric Card", systemImage: "square.and.arrow.up") }
                        Button { showTagEditorSheet = true } label: { Label("Edit Tags", systemImage: "tag") }
                        Button { appModel.downloadTrack(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .eeveeLiquidGlass(in: Circle(), albumTint: albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                            .realGlassEffectID("eeveeMenu", in: eeveeGlassNS)
                            .contentShape(Circle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .accessibilityLabel("More options")
                }
            }
        }
    }

    private func artworkHero(side: CGFloat, allowCanvas: Bool = true) -> some View {
        let canvas = appModel.playback.canvasState.current
        let canvasOn = appModel.playback.canvasState.isEnabled && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let radius: CGFloat = 12

        return ZStack {
            ArtworkImage(url: currentTrack?.artworkUrl, cornerRadius: radius, symbol: "music.note", size: side)

            if allowCanvas, canvasOn, let canvas {
                CanvasVideoView(
                    url: canvas.localSquareVideoURL ?? canvas.videoURL,
                    isEnabled: true,
                    fallbackURL: canvas.fallbackURL
                ) {
                    withAnimation(.easeInOut(duration: 0.35)) { isCanvasReady = true }
                }
                .opacity(isCanvasReady ? 1 : 0)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 32, x: 0, y: 12)
        .matchedGeometryEffect(id: "playerArtwork", in: namespace)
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
                Label(seekFlashText, systemImage: seekFlashForward ? "goforward.10" : "gobackward.10")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.65), in: Capsule())
            }
        }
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

    private var titleAndLikeRow: some View {
        let isFav = currentTrack.map { appModel.isFavorite(trackId: $0.id) } ?? playbackState.isFavorite
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(currentTrack?.title ?? "Not Playing")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.90)
                    .fixedSize(horizontal: false, vertical: true)
                if let track = currentTrack {
                    Button {
                        appModel.openArtist(for: track)
                    } label: {
                        HStack(spacing: 4) {
                            Text(track.artist)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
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
                    Text("Choose a track")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let track = currentTrack {
                Button {
                    favPulse += 1
                    Task { await appModel.toggleFavorite(for: track) }
                } label: {
                    Image(systemName: isFav ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(isFav ? colors.spotifyGreen : .white)
                        .symbolEffect(.bounce, value: reduceMotion ? false : isFav)
                        .frame(width: 44, height: 44)
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel(isFav ? "Remove from Liked Songs" : "Add to Liked Songs")
            }
        }
    }

    private var scrubberRow: some View {
        let duration = max(playbackState.durationMs, 1)
        let current = isScrubbing ? scrubPositionMs : Double(max(playbackState.positionMs, 0))
        let fraction = min(max(current / Double(duration), 0), 1)
        let elapsed = Int64(max(0, current))
        let remaining = max(0, playbackState.durationMs - elapsed)

        return VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = max(proxy.size.width, 1)
                let filled = width * CGFloat(fraction)
                let knob: CGFloat = isScrubbing ? 15 : 11
                let knobX = max(0, min(width - knob, filled - knob / 2))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.24)).frame(height: isScrubbing ? 5 : 3.5)
                    Capsule().fill(Color.white).frame(width: max(0, filled), height: isScrubbing ? 5 : 3.5)
                    Circle().fill(Color.white).frame(width: knob, height: knob).offset(x: knobX)
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isScrubbing = true
                            scrubPositionMs = Double(playbackState.durationMs) * Double(min(max(value.location.x / width, 0), 1))
                        }
                        .onEnded { value in
                            let target = Int64(Double(playbackState.durationMs) * Double(min(max(value.location.x / width, 0), 1)))
                            scrubPositionMs = Double(target)
                            Task { @MainActor in
                                await appModel.playback.seek(toMs: target)
                                isScrubbing = false
                            }
                        }
                )
            }
            .frame(height: 36)
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(formatClock(elapsed)) of \(formatClock(playbackState.durationMs))")
            .accessibilityAdjustableAction { direction in
                let delta: Int64 = direction == .increment ? 10_000 : -10_000
                let target = max(0, min(playbackState.durationMs, playbackState.positionMs + delta))
                Task { @MainActor in await appModel.playback.seek(toMs: target) }
            }

            HStack {
                Text(formatClock(elapsed))
                Spacer()
                Text(playbackState.durationMs > 0 ? "-\(formatClock(remaining))" : "--:--")
            }
            .font(.system(size: 11, weight: .regular).monospacedDigit())
            .foregroundStyle(.white.opacity(0.70))
        }
    }

    private func transportRow(compact: Bool) -> some View {
        let playSize: CGFloat = compact ? 58 : 66
        let repeatOn = playbackState.queue.repeatMode != .off

        return HStack(spacing: 0) {
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(playbackState.queue.shuffleEnabled ? colors.spotifyGreen : .white.opacity(0.85))
                    .frame(width: 44, height: 44)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Shuffle")

            Spacer(minLength: 4)

            Button {
                skipPulse += 1
                Task { await appModel.playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Previous")

            Spacer(minLength: 4)

            Button {
                playPulse += 1
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.black)
                        .offset(x: playbackState.isPlaying ? 0 : 2)
                        .opacity(playbackState.isBuffering ? 0.22 : 1)
                    if playbackState.isBuffering { ProgressView().tint(.black) }
                }
                .frame(width: playSize, height: playSize)
                .background(Color.white, in: Circle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel(playbackState.isPlaying ? "Pause" : "Play")

            Spacer(minLength: 4)

            Button {
                skipPulse += 1
                Task { await appModel.playback.skipNext() }
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Next")

            Spacer(minLength: 4)

            Button {
                appModel.playback.cycleRepeatMode()
            } label: {
                Image(systemName: playbackState.queue.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(repeatOn ? colors.spotifyGreen : .white.opacity(0.85))
                    .frame(width: 44, height: 44)
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel("Repeat")
        }
    }

    private var utilityRow: some View {
        let canvasOn = appModel.playback.canvasState.isEnabled
        let variant = topBarGlassVariant
        let rate = appModel.playback.audioEngine.effects.rate
        let speedActive = abs(rate - 1.0) > 0.01
        let sleepActive = playbackState.sleepTimerEndOfTrack || playbackState.sleepTimerRemainingSeconds != nil

        return RealGlassContainer(spacing: 10) {
            HStack(spacing: 8) {
                EeveeAirPlayRouteButton()
                    .frame(width: 44, height: 44)
                    .eeveeLiquidGlass(in: Circle(), albumTint: albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                    .realGlassEffectID("eeveeAirPlay", in: eeveeGlassNS)
                    .contentShape(Circle())
                    .accessibilityLabel("Connect to a device")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)

                        Button {
                            appModel.playback.cyclePlaybackSpeed()
                        } label: {
                            Text(speedActive ? String(format: "%.2gx", rate) : "1x")
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                                .foregroundStyle(speedActive ? colors.spotifyGreen : .white.opacity(0.92))
                                .padding(.horizontal, 11)
                                .frame(minWidth: 44, minHeight: 44)
                                .eeveeLiquidGlass(in: Capsule(style: .continuous), albumTint: speedActive ? colors.spotifyGreen : albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                                .realGlassEffectID("eeveeSpeedBtn", in: eeveeGlassNS)
                                .contentShape(Capsule(style: .continuous))
                        }
                        .pressScaleFeedback(scale: 0.94)
                        .accessibilityLabel("Cycle Playback Speed")

                        Button {
                            appModel.playback.cycleSleepTimer()
                        } label: {
                            Image(systemName: sleepActive ? "moon.zzz.fill" : "moon.zzz")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(sleepActive ? colors.spotifyGreen : .white.opacity(0.92))
                                .frame(width: 44, height: 44)
                                .eeveeLiquidGlass(in: Circle(), albumTint: sleepActive ? colors.spotifyGreen : albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                                .realGlassEffectID("eeveeSleepBtn", in: eeveeGlassNS)
                                .contentShape(Circle())
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel("Cycle Sleep Timer")

                        Button {
                            showStandBySheet = true
                        } label: {
                            Image(systemName: "clock")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .frame(width: 44, height: 44)
                                .eeveeLiquidGlass(in: Circle(), albumTint: albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                                .realGlassEffectID("eeveeStandByBtn", in: eeveeGlassNS)
                                .contentShape(Circle())
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel("StandBy Clock and Lyrics")

                        if currentTrack != nil {
                            Button {
                                canvasPulse += 1
                                appModel.playback.toggleCanvas()
                            } label: {
                                Label(canvasOn ? "Canvas" : "Canvas", systemImage: canvasOn ? "play.rectangle.fill" : "play.rectangle")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(canvasOn ? colors.spotifyGreen : .white.opacity(0.9))
                                    .padding(.horizontal, 11)
                                    .frame(minHeight: 44)
                                    .eeveeLiquidGlass(in: Capsule(style: .continuous), albumTint: canvasOn ? colors.spotifyGreen : albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                                    .realGlassEffectID("eeveeCanvasPill", in: eeveeGlassNS)
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .pressScaleFeedback(scale: 0.94)
                        }

                        Button {
                            showShareCardSheet = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .frame(width: 44, height: 44)
                                .eeveeLiquidGlass(in: Circle(), albumTint: albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                                .realGlassEffectID("eeveeShareBtn", in: eeveeGlassNS)
                                .contentShape(Circle())
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel("Share Lyric Card")

                        Button {
                            showQueueSheet = true
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .frame(width: 44, height: 44)
                                .eeveeLiquidGlass(in: Circle(), albumTint: albumTint, variant: variant, interactive: true, fallback: Color.white.opacity(0.12))
                                .realGlassEffectID("eeveeQueueBtn", in: eeveeGlassNS)
                                .contentShape(Circle())
                        }
                        .pressScaleFeedback(scale: 0.90)
                        .accessibilityLabel("Queue")
                    }
                }
            }
        }
    }


    private var lyricsCard: some View {
        let lines = appModel.playback.lyricsState.current?.lines ?? []
        let activeLine = currentLyricPreview(in: lines)

        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { showFullLyrics = true }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Lyrics")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.14), in: Circle())
                }

                if let activeLine {
                    Text(activeLine)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                } else {
                    Text("Tap to open synced lyrics & karaoke view")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .eeveeLiquidGlass(
                in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                albumTint: albumTint,
                interactive: true,
                fallback: Color.white.opacity(0.10)
            )
        }
        .buttonStyle(.plain)
    }

    private func currentLyricPreview(in lines: [LyricLine]) -> String? {
        guard !lines.isEmpty else { return nil }
        let pos = playbackState.positionMs
        if let active = lines.last(where: { $0.startMs <= pos }) {
            return active.text
        }
        return lines.first?.text
    }

    private func formatClock(_ ms: Int64) -> String {
        let sec = max(0, ms / 1000)
        return String(format: "%d:%02d", sec / 60, sec % 60)
    }

    private func jumpSeek(_ deltaMs: Int64, label: String, forward: Bool) {
        let raw = playbackState.positionMs + deltaMs
        let target = playbackState.durationMs > 0 ? max(0, min(playbackState.durationMs, raw)) : max(0, raw)
        seekFlashForward = forward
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
private struct EeveeAirPlayRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(red: 29.0 / 255.0, green: 185.0 / 255.0, blue: 84.0 / 255.0, alpha: 1)
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}