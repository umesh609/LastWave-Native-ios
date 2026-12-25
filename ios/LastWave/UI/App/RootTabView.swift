import SwiftUI

// MARK: - Dock Geometry Preference

private struct TabFramePreferenceKey: PreferenceKey {
    static let defaultValue: [AppTab: CGRect] = [:]

    static func reduce(value: inout [AppTab: CGRect], nextValue: () -> [AppTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private func dockSymbol(for tab: AppTab, isSelected: Bool) -> String {
    if isSelected { return tab.symbol }
    switch tab {
    case .home: return "house"
    case .search: return "magnifyingglass"
    case .library: return "square.stack"
    case .settings: return "gearshape"
    }
}

// MARK: - Root Tab View

struct RootTabView: View {
    @Namespace private var playerNS
    @Namespace private var dockNS

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @State private var syncCoordinator = DesktopPlaybackSyncCoordinator.shared
    @State private var tabFrames: [AppTab: CGRect] = [:]
    @State private var playTogglePulse = 0
    @State private var skipPulse = 0

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    /// Bottom safe clearance for scrollable content above the floating dock + playback bar.
    private var bottomClearance: CGFloat {
        let mini: CGFloat = currentTrack != nil ? layout.metrics.miniPlayerHeight + 10 : 0
        return mini + 64 + 24
    }

    /// Shadow strength shared by both floating bars; reacts to playback activity.
    private var barElevation: Double {
        if playbackState.isBuffering { return 1.20 }
        return playbackState.isPlaying ? 1.15 : 0.90
    }

    private var playbackGlow: Double {
        playbackState.isPlaying ? 0.26 : 0.0
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if theme.uiStyle == .clashWave {
                ClashShellView(
                    namespace: playerNS,
                    playTogglePulse: $playTogglePulse,
                    skipPulse: $skipPulse
                )
            } else {
                // iOS Settings-style grouped layer background (neutral gray → white / gray → black / AMOLED).
                AppBackdrop()
                    .ignoresSafeArea()

                // Selected Tab Content
                Group {
                    switch appModel.selectedTab {
                    case .home:
                        HomeView()
                    case .search:
                        SearchView()
                    case .library:
                        LibraryView()
                    case .settings:
                        SettingsView()
                    }
                }
                .transition(reduceMotion ? .opacity : .opacity.animation(.easeInOut(duration: 0.2)))

                // Floating Liquid Glass playback bar + navigation dock
                if !appModel.isNowPlayingPresented {
                    VStack(spacing: 8) {
                        if currentTrack != nil {
                            miniPlayerPill
                                .frame(maxWidth: 560)
                                .padding(.horizontal, max(layout.metrics.screenPadding, 12))
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        bottomTabBar
                            .padding(.horizontal, max(layout.metrics.screenPadding, 12))
                            .padding(.bottom, 6)
                    }
                    .frame(maxWidth: .infinity)
                    .zIndex(10)
                }

                // Full-Screen Now Playing Overlay
                if appModel.isNowPlayingPresented {
                    NowPlayingView(namespace: playerNS)
                        .zIndex(100)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            // Toast Overlay
            if let toastMessage = appModel.toast {
                VStack {
                    ToastOverlay(message: toastMessage) {
                        appModel.dismissToast()
                    }
                    .padding(.top, 16)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(200)
            }

            // First-Launch Onboarding Overlay Gate
            if !devicePrefs.profile.hasCompletedOnboarding {
                OnboardingView(embedded: false, onFinish: {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.gentle) {
                        devicePrefs.markOnboardingComplete()
                    }
                })
                .zIndex(300)
                .transition(.opacity)
            }
        }
        .environment(\.lastWaveBottomClearance, bottomClearance)
        .preferredColorScheme(theme.colorScheme)
        .tint(theme.accent)
        .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: playbackState.isPlaying)
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: appModel.isNowPlayingPresented)
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: theme.uiStyle)
        .sensoryFeedback(.impact(weight: .medium), trigger: playTogglePulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sheet(item: $syncCoordinator.prompt, onDismiss: {
            syncCoordinator.handleSheetDismissed()
        }) { prompt in
            DesktopPlaybackSyncSheet(prompt: prompt, coordinator: syncCoordinator)
        }
        .task {
            syncCoordinator.bind(appModel: appModel)
            RemoteDesktopManager.shared.startMonitoring()
            await appModel.bootstrap()
            if !appModel.hasLoadedHome {
                await appModel.loadHome()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                appModel.persistSessionSnapshot()
            }
        }
        .task(id: currentTrack?.id) {
            guard currentTrack != nil else { return }
            await appModel.playback.prepareCanvasForCurrentTrackIfNeeded()
        }
    }

    // MARK: Mini-Player Pill

    @ViewBuilder
    private var miniPlayerPill: some View {
        if let track = currentTrack {
            let isPlaying = playbackState.isPlaying
            let isBuffering = playbackState.isBuffering
            let isFavorite = appModel.isFavorite(trackId: track.id)
            let progress = progressFraction

            HStack(spacing: 12) {
                // Miniature Artwork (live Canvas loop while collapsed; only one Canvas player runs
                // at a time because this pill is removed while Now Playing is presented).
                let canvasActive = appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil
                Group {
                    if canvasActive, let canvas = appModel.playback.canvasState.current {
                        CanvasVideoView(url: canvas.videoURL, isEnabled: true)
                            .frame(width: layout.metrics.miniArtworkSize, height: layout.metrics.miniArtworkSize)
                            .clipShape(RoundedRectangle(cornerRadius: LastWaveRadius.artworkThumb, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: LastWaveRadius.artworkThumb, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                            )
                            .transition(.opacity)
                    } else {
                        ArtworkImage(
                            url: track.artworkUrl,
                            cornerRadius: LastWaveRadius.artworkThumb,
                            symbol: "music.note",
                            size: layout.metrics.miniArtworkSize
                        )
                        .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: canvasActive)
                .matchedGeometryEffect(id: "playerArtwork", in: playerNS)

                // Track Title & Artist
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                        if playbackState.sleepTimerEndOfTrack {
                            Image(systemName: "timer")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(theme.accentOnSurface)
                                .accessibilityLabel("Sleep timer: end of track")
                        } else if let remaining = playbackState.sleepTimerRemainingSeconds {
                            HStack(spacing: 2) {
                                Image(systemName: "timer")
                                    .font(.system(size: 9, weight: .bold))
                                Text(formatSleepCountdown(remaining))
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                            }
                            .foregroundStyle(theme.accentOnSurface)
                            .accessibilityLabel("Sleep timer: \(formatSleepCountdown(remaining)) remaining")
                        }
                    }
                }

                Spacer(minLength: 4)

                // Play / Pause
                Button {
                    playTogglePulse += 1
                    Task { await appModel.playback.togglePlayPause() }
                } label: {
                    ZStack {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(theme.primaryText)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .opacity(isBuffering ? 0.22 : 1.0)
                        if isBuffering {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.accentOnSurface)
                        }
                    }
                    .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: isPlaying)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: isBuffering)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                .accessibilityHint("Toggle playback")

                // Next Track
                Button {
                    skipPulse += 1
                    Task { await appModel.playback.skipNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Next Track")
                .accessibilityHint("Skip to the next song in queue")
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .frame(minHeight: layout.metrics.miniPlayerHeight)
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.primaryText.opacity(0.12))
                            .frame(height: 2.5)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [theme.accent, theme.accentSecondary],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(0, geo.size.width * progress), height: 2.5)
                            .animation(reduceMotion || !isPlaying ? nil : .easeOut(duration: 0.22), value: progress)
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(isPlaying ? 1.0 : 0.72)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 1.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: LastWaveRadius.miniPlayer, style: .continuous))
            .liquidGlassBar(
                cornerRadius: LastWaveRadius.miniPlayer,
                tint: theme.accent,
                tintOpacity: 0.12,
                elevation: barElevation,
                glowOpacity: playbackGlow
            )
            .contentShape(RoundedRectangle(cornerRadius: LastWaveRadius.miniPlayer, style: .continuous))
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
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Now playing: \(track.title) by \(track.artist)")
            .accessibilityHint("Double-tap to open Now Playing, swipe left or right to skip tracks")
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: theme.accent)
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

    private var progressFraction: CGFloat {
        let duration = playbackState.durationMs
        guard duration > 0 else { return 0 }
        let fraction = Double(playbackState.positionMs) / Double(duration)
        return CGFloat(min(max(fraction, 0), 1))
    }

    private func formatSleepCountdown(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }

    // MARK: Bottom Floating Pill Dock

    private var bottomTabBar: some View {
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
                        Image(systemName: dockSymbol(for: tab, isSelected: isSelected))
                            .font(.system(size: 18, weight: isSelected ? .semibold : .medium))
                            .symbolEffect(.bounce, value: reduceMotion ? false : isSelected)
                        if isSelected {
                            Text(tab.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .transition(.opacity.combined(with: .scale(scale: 0.86, anchor: .leading)))
                        }
                    }
                    .foregroundStyle(isSelected ? theme.accentOnSurface : theme.primaryText.opacity(0.68))
                    .padding(.horizontal, isSelected ? 18 : 14)
                    .frame(minWidth: 48, minHeight: 48)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(theme.accent.opacity(theme.isDark ? 0.20 : 0.14))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(theme.accentOnSurface.opacity(0.24), lineWidth: 0.75)
                                )
                                .matchedGeometryEffect(id: "activeTabPill", in: dockNS)
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .pressScaleFeedback(scale: 0.96)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: TabFramePreferenceKey.self,
                            value: [tab: geo.frame(in: .named("FloatingDockSpace"))]
                        )
                    }
                )
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint("Switch to \(tab.title) tab")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: 520)
        .liquidGlassBar(
            cornerRadius: LastWaveRadius.dock,
            tint: theme.accent,
            tintOpacity: 0.12,
            elevation: barElevation,
            glowOpacity: playbackGlow * 0.6
        )
        .coordinateSpace(.named("FloatingDockSpace"))
        .onPreferenceChange(TabFramePreferenceKey.self) { frames in
            Task { @MainActor in
                tabFrames = frames
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 10, coordinateSpace: .named("FloatingDockSpace"))
                .onChanged { value in
                    guard let hit = tabFrames.first(where: { $0.value.insetBy(dx: -8, dy: -8).contains(value.location) })?.key,
                          hit != appModel.selectedTab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = hit
                    }
                }
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: theme.accent)
    }
}
