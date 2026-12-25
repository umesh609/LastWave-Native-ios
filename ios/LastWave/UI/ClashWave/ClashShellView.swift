import SwiftUI

private struct ClashTabFrameKey: PreferenceKey {
    static let defaultValue: [AppTab: CGRect] = [:]

    static func reduce(value: inout [AppTab: CGRect], nextValue: () -> [AppTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private func clashDockSymbol(for tab: AppTab, isSelected: Bool) -> String {
    if isSelected { return tab.symbol }
    switch tab {
    case .home: return "house"
    case .search: return "magnifyingglass"
    case .library: return "square.stack"
    case .settings: return "gearshape"
    }
}

// MARK: - Wave Signature Shell

/// Pure-SwiftUI connected-card shell matching the Wave Signature visual language.
/// Uses strictly flat tonal surfaces (zero Material / blur / shaders).
struct ClashShellView: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Namespace private var clashDockNS
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showStatsSheet = false
    @State private var tabFrames: [AppTab: CGRect] = [:]

    private var tokens: WaveColors {
        WaveColors(theme: theme)
    }

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            tokens.background
                .ignoresSafeArea()

            Group {
                switch appModel.selectedTab {
                case .home:
                    ClashHomeView(onOpenStats: { showStatsSheet = true })
                case .search:
                    ClashSearchView()
                case .library:
                    ClashLibraryView()
                case .settings:
                    SettingsView()
                }
            }
            .transition(reduceMotion ? .opacity : .opacity.animation(.easeInOut(duration: 0.18)))

            if !appModel.isNowPlayingPresented {
                VStack(spacing: 8) {
                    if currentTrack != nil {
                        clashMiniPlayer
                            .frame(maxWidth: 560)
                            .padding(.horizontal, max(layout.metrics.screenPadding, 12))
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    clashDock
                        .padding(.horizontal, max(layout.metrics.screenPadding, 12))
                        .padding(.bottom, 6)
                }
                .frame(maxWidth: .infinity)
                .zIndex(10)
            }

            if appModel.isNowPlayingPresented {
                ClashPlayerView(namespace: namespace)
                    .zIndex(100)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showStatsSheet) {
            ClashStatsSheet()
        }
    }

    // MARK: Mini-Player

    @ViewBuilder
    private var clashMiniPlayer: some View {
        if let track = currentTrack {
            let isPlaying = playbackState.isPlaying
            let isBuffering = playbackState.isBuffering
            let isFavorite = appModel.isFavorite(trackId: track.id)
            let progress = progressFraction
            let artSize = layout.metrics.miniArtworkSize
            let canvasActive = appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Group {
                        if canvasActive, let canvas = appModel.playback.canvasState.current {
                            CanvasVideoView(url: canvas.videoURL, isEnabled: true)
                                .frame(width: artSize, height: artSize)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .transition(.opacity)
                        } else {
                            ArtworkImage(url: track.artworkUrl, cornerRadius: 12, symbol: "music.note", size: artSize)
                                .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: canvasActive)
                    .matchedGeometryEffect(id: "playerArtwork", in: namespace)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .waveFont(.rowTitle)
                            .foregroundStyle(tokens.primary)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(track.artist)
                                .waveFont(.rowSubtitle)
                                .foregroundStyle(tokens.secondary)
                                .lineLimit(1)
                            if playbackState.sleepTimerEndOfTrack {
                                Image(systemName: "timer")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(tokens.accentText)
                            } else if let remaining = playbackState.sleepTimerRemainingSeconds {
                                Text(formatSleepCountdown(remaining))
                                    .waveFont(.clock)
                                    .foregroundStyle(tokens.accentText)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        playTogglePulse += 1
                        Task { await appModel.playback.togglePlayPause() }
                    } label: {
                        ZStack {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .opacity(isBuffering ? 0.22 : 1.0)
                            if isBuffering {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(tokens.onAccent)
                            }
                        }
                    }
                    .buttonStyle(WaveCircleStyle(side: 40, isProminent: true))
                    .accessibilityLabel(isPlaying ? "Pause" : "Play")

                    Button {
                        skipPulse += 1
                        Task { await appModel.playback.skipNext() }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .buttonStyle(WaveCircleStyle(side: 38))
                    .accessibilityLabel("Next Track")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(minHeight: layout.metrics.miniPlayerHeight)

                WaveProgressLine(
                    progress: progress,
                    accent: tokens.accent,
                    trackColor: tokens.control,
                    isPlaying: isPlaying
                )
                .padding(.horizontal, 18)
                .padding(.bottom, 4)
            }
            .background(
                RoundedRectangle(cornerRadius: WaveMetrics.groupRadius, style: .continuous)
                    .fill(tokens.card.mixed(with: tokens.accent, fraction: theme.isDark ? 0.10 : 0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: WaveMetrics.groupRadius, style: .continuous)
                            .strokeBorder(isPlaying ? tokens.accent.opacity(0.32) : tokens.hairline, lineWidth: 0.85)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: WaveMetrics.groupRadius, style: .continuous))
            .shadow(color: .black.opacity(theme.isDark ? 0.36 : 0.09), radius: 16, x: 0, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: WaveMetrics.groupRadius, style: .continuous))
            .onTapGesture {
                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                    appModel.isNowPlayingPresented = true
                }
            }
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if abs(dx) > abs(dy) * 1.25 {
                            if dx < -54 {
                                skipPulse += 1
                                Task { await appModel.playback.skipNext() }
                            } else if dx > 54 {
                                skipPulse += 1
                                Task { await appModel.playback.skipPrevious() }
                            }
                        } else if dy < -36 && abs(dy) > abs(dx) {
                            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                appModel.isNowPlayingPresented = true
                            }
                        }
                    }
            )
            .contextMenu {
                Button {
                    Task { await appModel.toggleFavorite(for: track) }
                } label: {
                    Label(isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "heart.slash" : "heart")
                }
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.isNowPlayingPresented = true
                    }
                } label: {
                    Label("Open Now Playing", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
        }
    }

    // MARK: Solid Tonal Dock

    private var clashDock: some View {
        HStack(spacing: 6) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = appModel.selectedTab == tab
                Button {
                    guard appModel.selectedTab != tab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: isSelected ? 7 : 0) {
                        Image(systemName: clashDockSymbol(for: tab, isSelected: isSelected))
                            .font(.system(size: 17, weight: isSelected ? .bold : .medium))
                        if isSelected {
                            Text(tab.title)
                                .waveFont(.chipLabel)
                                .lineLimit(1)
                                .fixedSize()
                                .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .leading)))
                        }
                    }
                    .foregroundStyle(isSelected ? tokens.onAccent : tokens.secondary)
                    .padding(.horizontal, isSelected ? 18 : 14)
                    .frame(minWidth: 48, minHeight: 48)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(tokens.accent)
                                .matchedGeometryEffect(id: "clashDockActiveTab", in: clashDockNS)
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .pressScaleFeedback(scale: 0.96)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ClashTabFrameKey.self,
                            value: [tab: geo.frame(in: .named("ClashDockSpace"))]
                        )
                    }
                )
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: 500)
        .background(
            Capsule(style: .continuous)
                .fill(tokens.card)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(tokens.hairline, lineWidth: 0.8)
                )
        )
        .shadow(color: .black.opacity(theme.isDark ? 0.38 : 0.10), radius: 18, x: 0, y: 8)
        .coordinateSpace(.named("ClashDockSpace"))
        .onPreferenceChange(ClashTabFrameKey.self) { frames in
            Task { @MainActor in
                tabFrames = frames
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 10, coordinateSpace: .named("ClashDockSpace"))
                .onChanged { value in
                    guard let hit = tabFrames.first(where: { $0.value.insetBy(dx: -8, dy: -8).contains(value.location) })?.key,
                          hit != appModel.selectedTab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = hit
                    }
                }
        )
    }

    private var progressFraction: CGFloat {
        let duration = playbackState.durationMs
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(Double(playbackState.positionMs) / Double(duration), 0), 1))
    }

    private func formatSleepCountdown(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}