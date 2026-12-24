import SwiftUI
import UIKit

// MARK: - Full-Screen Now Playing View

struct NowPlayingView: View {
    let namespace: Namespace.ID

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var isScrubbing = false
    @State private var scrubPositionMs: Double = 0
    @State private var showLyrics = false
    @State private var showQueueSheet = false
    @State private var showEqualizerSheet = false
    @State private var showTagEditorSheet = false
    @State private var showShareCardSheet = false
    @State private var showListenTogetherSheet = false

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    var body: some View {
        ZStack {
            // Background Canvas / Mesh Gradient
            backgroundLayer

            // Scrim overlay for legibility
            Color.black.opacity(theme.colorScheme == .light ? 0.25 : 0.45)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 12)

                ScrollView {
                    VStack(spacing: max(16, 24 * layout.metrics.densityScale)) {
                        // Badges Row (Hi-Res DAC, Music Haptics, Automix)
                        badgesRow
                            .padding(.top, 8)

                        // Artwork Frame or Lyrics View
                        if showLyrics {
                            SurfaceCard(cornerRadius: 32, padding: 12) {
                                LyricsView(isExpanded: true) {
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                        showLyrics = false
                                    }
                                }
                            }
                            .frame(height: layout.metrics.heroArtworkSize * 1.35)
                        } else {
                            artworkCard
                        }

                        // Track Information & Favorite Button
                        trackInfoRow

                        // Seek Slider & Timers
                        seekBar

                        // Transport Controls
                        transportRow

                        // Secondary Action Quick Bar
                        secondaryActionsRow
                    }
                    .padding(.horizontal, layout.metrics.screenPadding)
                    .padding(.bottom, 24)
                    .frame(maxWidth: layout.metrics.maxContentWidth)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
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
    }

    // MARK: Background Layer

    private var backgroundLayer: some View {
        ZStack {
            // Mesh gradient derived from artwork or theme
            CrossfadingMeshBackdrop(
                colors: appModel.artworkMeshColors.isEmpty
                    ? theme.meshColors(alpha: 0.9)
                    : appModel.artworkMeshColors,
                transitionKey: currentTrack?.id ?? "np"
            )

            // Canvas Muted Video Layer
            if appModel.playback.canvasState.isEnabled,
               let canvas = appModel.playback.canvasState.current {
                CanvasVideoView(url: canvas.videoURL, isEnabled: true)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
    }

    // MARK: Top Bar

    private var topBar: some View {
        HStack {
            Button {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                    appModel.isNowPlayingPresented = false
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
            .accessibilityLabel("Dismiss Now Playing")

            Spacer()

            VStack(spacing: 2) {
                Text("PLAYING FROM")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.secondaryText)
                    .tracking(1.2)
                Text(playbackState.queue.sourceLabel)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
            }

            Spacer()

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

                if currentTrack != nil {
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
                }

                Button {
                    showListenTogetherSheet = true
                } label: {
                    Label("Listen Together (Jam)", systemImage: "person.2.wave.2")
                }

                Menu("Sleep Timer") {
                    Button("Off") { appModel.playback.setSleepTimer(seconds: nil) }
                    Button("15 Minutes") { appModel.playback.setSleepTimer(seconds: 900) }
                    Button("30 Minutes") { appModel.playback.setSleepTimer(seconds: 1800) }
                    Button("45 Minutes") { appModel.playback.setSleepTimer(seconds: 2700) }
                    Button("60 Minutes") { appModel.playback.setSleepTimer(seconds: 3600) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 40, tint: theme.accent))
        }
        .padding(.horizontal, 20)
    }

    // MARK: Badges Row

    private var badgesRow: some View {
        HStack(spacing: 8) {
            // Quality / Hi-Res DAC Badge
            if let specs = playbackState.audioSpecs {
                StatusBadge(
                    text: specs.isHiRes ? "Hi-Res DAC (\(Int(specs.outputSampleRateHz / 1000))kHz)" : (specs.isLossless ? "Lossless FLAC" : specs.sourceName),
                    symbol: specs.isHiRes ? "waveform.badge.magnifyingglass" : "bolt.horizontal.fill",
                    tint: specs.isHiRes ? .yellow : theme.accent
                )
            } else if let quality = playbackState.playingQualityTier {
                StatusBadge(
                    text: quality.displayName,
                    symbol: "sparkles",
                    tint: theme.accent
                )
            }

            // Music Haptics Pulse Badge
            if appModel.playback.hapticsEngine.state.config.enabled {
                Button {
                    appModel.playback.hapticsEngine.toggle()
                } label: {
                    HStack(spacing: 4) {
                        PlayingBarsView(
                            isAnimating: playbackState.isPlaying && appModel.playback.hapticsEngine.state.isActive,
                            color: theme.accent,
                            barCount: 3
                        )
                        Text("Haptics")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .capsuleSurface(tint: theme.accent, intensity: 0.8)
                }
                .buttonStyle(.plain)
            }

            // Canvas Video Indicator Badge
            if appModel.playback.canvasState.current != nil {
                Button {
                    appModel.playback.canvasState.isEnabled.toggle()
                } label: {
                    StatusBadge(
                        text: "Canvas",
                        symbol: appModel.playback.canvasState.isEnabled ? "video.fill" : "video.slash",
                        tint: appModel.playback.canvasState.isEnabled ? .green : .gray
                    )
                }
                .buttonStyle(.plain)
            }

            // Automix Telemetry Badge
            if playbackState.automixTelemetry.isBlending {
                StatusBadge(
                    text: "Automix · \(playbackState.automixTelemetry.phaseLabel)",
                    symbol: "arrow.triangle.2.circlepath",
                    tint: .purple
                )
            }
        }
    }

    // MARK: Artwork Card

    private var artworkCard: some View {
        ZStack {
            ArtworkImage(
                url: currentTrack?.artworkUrl,
                cornerRadius: layout.metrics.cardCornerRadius,
                symbol: "music.note",
                size: nil
            )
            .aspectRatio(1.0, contentMode: .fit)
            .frame(maxWidth: layout.metrics.heroArtworkSize * 1.15)
            .matchedGeometryEffect(id: "playerArtwork", in: namespace)
            .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 14)

        }
        .padding(.vertical, 8)
    }

    // MARK: Track Info Row

    private var trackInfoRow: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(currentTrack?.title ?? "Not Playing")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)

                Text(currentTrack?.artist ?? "Select a track to start playback")
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }

            Spacer()

            if let track = currentTrack {
                Button {
                    Task { await appModel.toggleFavorite(for: track) }
                } label: {
                    Image(systemName: appModel.isFavorite(trackId: track.id) ? "heart.fill" : "heart")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(appModel.isFavorite(trackId: track.id) ? Color.red : theme.primaryText)
                }
                .buttonStyle(SurfaceIconButtonStyle(size: 48, tint: appModel.isFavorite(trackId: track.id) ? .red : theme.accent))
                .accessibilityLabel(appModel.isFavorite(trackId: track.id) ? "Remove from Favorites" : "Add to Favorites")
            }
        }
    }

    // MARK: Seek Bar

    private var seekBar: some View {
        let duration = Double(playbackState.durationMs)
        let currentPos = isScrubbing ? scrubPositionMs : Double(playbackState.positionMs)

        return VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { currentPos },
                    set: { newValue in
                        isScrubbing = true
                        scrubPositionMs = newValue
                    }
                ),
                in: 0...max(duration, 1),
                onEditingChanged: { editing in
                    if !editing {
                        Task { @MainActor in
                            await appModel.playback.seek(toMs: Int64(scrubPositionMs))
                            isScrubbing = false
                        }
                    }
                }
            )
            .tint(theme.accent)

            HStack {
                Text(formatTime(Int64(currentPos)))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Text("-\(formatTime(max(0, Int64(duration - currentPos))))")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
            }
        }
    }

    // MARK: Transport Controls

    private var transportRow: some View {
        HStack(spacing: 20) {
            // Shuffle
            Button {
                appModel.playback.toggleShuffle()
            } label: {
                Image(systemName: playbackState.queue.shuffleEnabled ? "shuffle.circle.fill" : "shuffle")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(playbackState.queue.shuffleEnabled ? theme.accent : theme.secondaryText)
            }

            Spacer()

            // Skip Previous
            Button {
                Task { await appModel.playback.skipPrevious() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 24, weight: .bold))
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 52, tint: theme.accent))

            // Play / Pause Circle
            Button {
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    if playbackState.isBuffering {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .bold))
                            .offset(x: playbackState.isPlaying ? 0 : 2)
                    }
                }
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 72, tint: theme.accent))

            // Skip Next
            Button {
                Task { await appModel.playback.skipNext() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 24, weight: .bold))
            }
            .buttonStyle(SurfaceIconButtonStyle(size: 52, tint: theme.accent))

            Spacer()

            // Repeat Cycle
            Button {
                appModel.playback.cycleRepeatMode()
            } label: {
                Image(systemName: repeatIcon)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(playbackState.queue.repeatMode != .off ? theme.accent : theme.secondaryText)
            }
        }
        .padding(.vertical, 8)
    }

    private var repeatIcon: String {
        switch playbackState.queue.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat.circle.fill"
        case .one: return "repeat.1.circle.fill"
        }
    }

    // MARK: Secondary Actions Row

    private var secondaryActionsRow: some View {
        HStack(spacing: 14) {
            // Lyrics Toggle
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    showLyrics.toggle()
                }
            } label: {
                Label("Lyrics", systemImage: "quote.bubble.fill")
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: showLyrics ? theme.accent : nil, prominent: showLyrics))

            // Queue
            Button {
                showQueueSheet = true
            } label: {
                Label("Queue", systemImage: "list.bullet")
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))

            // Studio / EQ
            Button {
                showEqualizerSheet = true
            } label: {
                Label("Studio", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accent))
        }
    }

    private func formatTime(_ ms: Int64) -> String {
        let totalSeconds = max(0, ms / 1000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Shareable Lyric Quote Card Sheet

struct ShareLyricCardSheet: View {
    let track: PlayableTrack

    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var selectedLineIndex: Int = 0
    @State private var selectedPalette: LastWavePalette = .cobalt
    @State private var showTranslation: Bool = true
    @State private var renderedImage: UIImage?

    private var lines: [LyricLine] {
        appModel.playback.lyricsState.current?.lines ?? []
    }

    var body: some View {
        ZStack {
            AppBackdrop()

            VStack(spacing: 0) {
                SheetHeader(
                    title: "Share Lyric Card",
                    subtitle: track.title,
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
                        VStack(spacing: 20) {
                            cardPreview
                                .padding(.top, 10)
                            lineSelectorCard
                            styleOptionsCard

                            if let renderedImage {
                                ShareLink(
                                    item: Image(uiImage: renderedImage),
                                    preview: SharePreview("Lyric Card", image: Image(uiImage: renderedImage))
                                ) {
                                    Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                }
                                .buttonStyle(ProminentButtonStyle())
                            }
                        }
                        .padding(20)
                    }
                }
            }
        }
        .onAppear {
            if let activeIndex = appModel.playback.lyricsState.activeLineIndex, lines.indices.contains(activeIndex) {
                selectedLineIndex = activeIndex
            }
            renderCard()
        }
        .onChange(of: selectedLineIndex) { _, _ in renderCard() }
        .onChange(of: selectedPalette) { _, _ in renderCard() }
        .onChange(of: showTranslation) { _, _ in renderCard() }
        .onChange(of: lines.count) { _, count in
            selectedLineIndex = count > 0 ? max(0, min(selectedLineIndex, count - 1)) : 0
            renderCard()
        }
    }

    private var selectedLineText: String {
        guard lines.indices.contains(selectedLineIndex) else { return "" }
        return lines[selectedLineIndex].text
    }

    private var cardPreview: some View {
        ZStack {
            if let renderedImage {
                Image(uiImage: renderedImage)
                    .resizable()
                    .scaledToFit()
                    .cornerRadius(24)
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
        SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Select Lyric Quote")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Spacer()
                    Text("\(selectedLineIndex + 1) of \(lines.count)")
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                }

                HStack(spacing: 12) {
                    Button {
                        if selectedLineIndex > 0 { selectedLineIndex -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 38, tint: theme.accent))
                    .disabled(selectedLineIndex <= 0)

                    Text(selectedLineText)
                        .font(.system(.body, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    Button {
                        if selectedLineIndex + 1 < lines.count { selectedLineIndex += 1 }
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(SurfaceIconButtonStyle(size: 38, tint: theme.accent))
                    .disabled(selectedLineIndex + 1 >= lines.count)
                }
            }
        }
    }

    private var styleOptionsCard: some View {
        SurfaceCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Color Palette")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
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
                                            .strokeBorder(Color.white.opacity(selectedPalette == palette ? 0.95 : 0.2), lineWidth: selectedPalette == palette ? 2.5 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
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
        guard lines.indices.contains(selectedLineIndex) else { return }
        let line = lines[selectedLineIndex]
        let paletteColors = selectedPalette.colors

        let cardView = LyricQuoteCardView(
            track: track,
            line: line,
            colors: paletteColors,
            showTranslation: showTranslation
        )

        let renderer = ImageRenderer(content: cardView.frame(width: 1080, height: 1350))
        renderer.scale = 1.0

        if let image = renderer.uiImage {
            self.renderedImage = image
        }
    }
}

private struct LyricQuoteCardView: View {
    let track: PlayableTrack
    let line: LyricLine
    let colors: [Color]
    let showTranslation: Bool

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
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Lossless Hi-Fi")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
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

                    Text(line.text)
                        .font(.system(size: 52, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 12)
                        .fixedSize(horizontal: false, vertical: true)

                    if showTranslation, let sub = line.translatedText ?? line.romanizedText, !sub.isEmpty {
                        Text(sub)
                            .font(.system(size: 32, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.85))
                            .italic()
                    }
                }

                Spacer()

                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(track.title)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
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
