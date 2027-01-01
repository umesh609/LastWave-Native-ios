import SwiftUI
import UIKit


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


struct RootTabView: View {
    @Namespace private var playerNS
    @Namespace private var glassMorphNS

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var syncCoordinator = DesktopPlaybackSyncCoordinator.shared
    @State private var tabFrames: [AppTab: CGRect] = [:]
    @State private var isDraggingDock = false
    @State private var dockDragX: CGFloat? = nil
    @State private var miniPlayerDragY: CGFloat = 0
    @State private var playTogglePulse = 0
    @State private var skipPulse = 0
    @State private var rootTopSafeInset: CGFloat = 0

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    private var isBottomMiniPlayer: Bool {
        MiniPlayerLayoutPreferencesStore.shared.config.placement == .bottom
    }

    private var usesSystemTabBar: Bool {
        if #available(iOS 26.1, *) {
            return UIDevice.current.userInterfaceIdiom == .phone
        }
        return false
    }

    private var bottomClearance: CGFloat {
        let mini: CGFloat = (isBottomMiniPlayer && currentTrack != nil) ? layout.metrics.miniPlayerHeight + 14 : 0
        return mini + 72 + 24
    }

    private var barElevation: Double {
        if playbackState.isBuffering { return 1.20 }
        return playbackState.isPlaying ? 1.15 : 0.90
    }

    private var playbackGlow: Double {
        playbackState.isPlaying ? 0.26 : 0.0
    }

    var body: some View {
        @Bindable var model = appModel
        return ZStack(alignment: .bottom) {
            switch theme.uiStyle {
            case .waves:
                WavesShellView(
                    namespace: playerNS,
                    playTogglePulse: $playTogglePulse,
                    skipPulse: $skipPulse
                )
            case .kavsoft:
                KavsoftShellView(
                    namespace: playerNS,
                    playTogglePulse: $playTogglePulse,
                    skipPulse: $skipPulse
                )
            case .eeveeSpotify:
                EeveeShellView(
                    namespace: playerNS,
                    playTogglePulse: $playTogglePulse,
                    skipPulse: $skipPulse
                )
            case .appleMusic:
                appleMusicShell
            }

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
        .background {
            AppBackdrop()
                .ignoresSafeArea(.all)
        }
        .background {
            ZStack {
                Color.clear
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                        layout.syncLiveScreen(size: newSize, store: devicePrefs)
                    }
                    .ignoresSafeArea(.keyboard)
                GeometryReader { geo in
                    Color.clear
                        .onChange(of: geo.safeAreaInsets.top, initial: true) { _, val in
                            if val > 0 && rootTopSafeInset != val {
                                rootTopSafeInset = val
                            }
                        }
                }
            }
        }
        .environment(\.lastWaveRootTopInset, rootTopSafeInset)
        .preferredColorScheme(theme.colorScheme)
        .tint(theme.accent)
        .animation(reduceMotion ? nil : ExpressiveMotion.gentle, value: playbackState.isPlaying)
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: theme.uiStyle)
        .sensoryFeedback(.impact(weight: .medium), trigger: playTogglePulse)
        .sensoryFeedback(.impact(weight: .light), trigger: skipPulse)
        .sensoryFeedback(.selection, trigger: appModel.selectedTab)
        .sheet(item: $syncCoordinator.prompt, onDismiss: {
            syncCoordinator.handleSheetDismissed()
        }) { prompt in
            DesktopPlaybackSyncSheet(prompt: prompt, coordinator: syncCoordinator)
        }
        .sheet(item: $model.presentedArtistRequest) { request in
            ArtistDetailSheet(initialRequest: request)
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
            if newPhase == .active {
                Task { await appModel.loadHome() }
            } else {
                appModel.persistSessionSnapshot()
            }
        }
        .task(id: currentTrack?.id) {
            appModel.recordTrackPlayback(currentTrack)
            if let track = currentTrack {
                await appModel.refreshArtworkColors(for: track, fallback: theme.meshColors(alpha: 0.92))
                theme.updateArtworkAccent(from: appModel.artworkMeshColors, hasTrack: true)
                await appModel.playback.prepareCanvasForCurrentTrackIfNeeded()
            } else {
                appModel.artworkMeshColors = theme.meshColors(alpha: 0.92)
                theme.updateArtworkAccent(from: [], hasTrack: false)
            }
        }
        .onChange(of: appModel.artworkMeshColors) { _, newColors in
            theme.updateArtworkAccent(from: newColors, hasTrack: currentTrack != nil)
        }
        .onChange(of: theme.autoAlbumArtColor) { _, _ in
            theme.updateArtworkAccent(from: appModel.artworkMeshColors, hasTrack: currentTrack != nil)
        }
    }


    private var appleMusicShell: some View {
        @Bindable var model = appModel
        return ZStack(alignment: .bottom) {
            if #available(iOS 26.1, *), usesSystemTabBar {
                appleMusicSystemShell
            } else {
                appleMusicFloatingShell
            }

            if !isBottomMiniPlayer, !appModel.isNowPlayingPresented, currentTrack != nil {
                AdaptiveMiniPlayerDock()
                    .zIndex(15)
            }
        }
        .fullScreenCover(isPresented: $model.isNowPlayingPresented, onDismiss: {
            appModel.flushPendingArtistRequest()
        }) {
            NowPlayingView(namespace: playerNS)
        }
    }

    @available(iOS 26.1, *)
    private var appleMusicSystemShell: some View {
        @Bindable var model = appModel
        return TabView(selection: $model.selectedTab) {
            appleMusicTabPage(for: .home)
            appleMusicTabPage(for: .search)
            appleMusicTabPage(for: .library)
            appleMusicTabPage(for: .settings)
        }
        .tint(theme.glassSelectedForeground)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: isBottomMiniPlayer && currentTrack != nil && !appModel.isNowPlayingPresented) {
            AppleMusicAccessoryMiniPlayer(
                namespace: playerNS,
                playTogglePulse: $playTogglePulse,
                skipPulse: $skipPulse
            )
        }
        .background { AppBackdrop().ignoresSafeArea(.all) }
        .environment(\.lastWaveBottomClearance, (isBottomMiniPlayer && currentTrack != nil) ? (layout.metrics.miniPlayerHeight + 36) : 36)
    }

    private func appleMusicTabPage(for tab: AppTab) -> some View {
        Group {
            switch tab {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AppBackdrop().ignoresSafeArea(.all) }
        .tabItem { Label(tab.title, systemImage: tab.symbol) }
        .tag(tab)
    }

    private var appleMusicFloatingShell: some View {
        ZStack(alignment: .bottom) {
            AppBackdrop()
                .ignoresSafeArea(.all)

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

            if !appModel.isNowPlayingPresented {
                RealGlassContainer(spacing: 24) {
                    VStack(spacing: 8) {
                        if isBottomMiniPlayer && currentTrack != nil {
                            miniPlayerPill
                                .frame(maxWidth: 560)
                                .padding(.horizontal, max(layout.metrics.screenPadding, 12))
                                .realGlassEffectID("miniPlayer", in: glassMorphNS)
                                .realGlassTransitionMatched()
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        bottomTabBar
                            .padding(.horizontal, max(layout.metrics.screenPadding, 12))
                            .padding(.bottom, 6)
                            .realGlassEffectID("dockBar", in: glassMorphNS)
                            .realGlassTransitionMatched()
                    }
                }
                .frame(maxWidth: .infinity)
                .zIndex(10)
            }
        }
        .environment(\.lastWaveBottomClearance, bottomClearance)
    }


    @ViewBuilder
    private var miniPlayerPill: some View {
        if let track = currentTrack {
            let isPlaying = playbackState.isPlaying
            let isBuffering = playbackState.isBuffering
            let isFavorite = appModel.isFavorite(trackId: track.id)
            let progress = progressFraction

            HStack(spacing: 12) {
                let canvasActive = !appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
                Group {
                    if canvasActive, let canvas = appModel.playback.canvasState.current {
                        CanvasVideoView(url: canvas.localSquareVideoURL ?? canvas.videoURL, isEnabled: true, fallbackURL: canvas.fallbackURL)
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
            .scaleEffect(
                x: (miniPlayerDragY < 0 && !reduceMotion) ? max(0.97, 1.0 + miniPlayerDragY / 2400) : 1.0,
                y: (miniPlayerDragY < 0 && !reduceMotion) ? min(1.06, 1.0 - miniPlayerDragY / 650) : 1.0,
                anchor: .bottom
            )
            .offset(
                y: miniPlayerDragY < 0
                    ? -pow(-miniPlayerDragY, 0.78) * 1.35
                    : min(miniPlayerDragY * 0.22, 14)
            )
            .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: miniPlayerDragY == 0)
            .onTapGesture {
                appModel.isNowPlayingPresented = true
            }
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if abs(dy) > abs(dx) * 1.15 && dy < 0 {
                            miniPlayerDragY = dy
                        }
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            miniPlayerDragY = 0
                        }
                        if abs(dx) > abs(dy) * 1.25 {
                            if dx < -54 {
                                skipPulse += 1
                                Task { await appModel.playback.skipNext() }
                            } else if dx > 54 {
                                skipPulse += 1
                                Task { await appModel.playback.skipPrevious() }
                            }
                        } else if dy < -36 && abs(dy) > abs(dx) {
                            appModel.isNowPlayingPresented = true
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
                    appModel.isNowPlayingPresented = true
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


    private var bottomTabBar: some View {
        let lensTint = theme.glassSelectedLensTint
        let lensFallback = reduceTransparency
            ? theme.accent
            : lensTint.opacity(theme.isDark ? 0.28 : 0.22)
        let activeForeground = theme.glassAdjustedForeground(for: theme.accent, reduceTransparency: reduceTransparency)
        let inactiveForeground = theme.glassUnselectedForeground

        return HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = appModel.selectedTab == tab
                Button {
                    guard appModel.selectedTab != tab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: isSelected ? 6 : 0) {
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
                    .foregroundStyle(isSelected ? activeForeground : inactiveForeground)
                    .padding(.horizontal, isSelected ? 16 : 12)
                    .frame(minWidth: 46, minHeight: 48)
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
        .background(alignment: .leading) {
            GeometryReader { trackGeo in
                if let frame = tabFrames[appModel.selectedTab] {
                    let lensWidth = max(frame.width, 46)
                    let halfW = lensWidth / 2
                    let targetCenter = dockDragX ?? frame.midX
                    let clampedCenter = min(max(targetCenter, halfW + 8), max(trackGeo.size.width - halfW - 8, halfW + 8))
                    let offsetX = clampedCenter - halfW

                    Capsule(style: .continuous)
                        .fill(Color.clear)
                        .frame(width: lensWidth, height: max(frame.height, 44))
                        .realLiquidGlass(
                            in: Capsule(style: .continuous),
                            tint: lensTint,
                            tintOpacity: theme.isDark ? 0.32 : 0.24,
                            interactive: true,
                            fallbackColor: lensFallback
                        )
                        .realGlassEffectID("activeTabLens", in: glassMorphNS)
                        .scaleEffect(
                            x: (isDraggingDock && !reduceMotion) ? 1.06 : 1.0,
                            y: (isDraggingDock && !reduceMotion) ? 1.10 : 1.0
                        )
                        .offset(x: offsetX, y: (trackGeo.size.height - max(frame.height, 44)) / 2)
                        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: appModel.selectedTab)
                        .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: isDraggingDock)
                }
            }
        }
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
            DragGesture(minimumDistance: 8, coordinateSpace: .named("FloatingDockSpace"))
                .onChanged { value in
                    if !isDraggingDock { isDraggingDock = true }
                    dockDragX = value.location.x
                    guard let hit = tabFrames.first(where: { $0.value.insetBy(dx: -8, dy: -8).contains(value.location) })?.key,
                          hit != appModel.selectedTab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = hit
                    }
                }
                .onEnded { value in
                    if let hit = tabFrames.min(by: { abs($0.value.midX - value.location.x) < abs($1.value.midX - value.location.x) })?.key,
                       hit != appModel.selectedTab {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                            appModel.selectedTab = hit
                        }
                    }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                        dockDragX = nil
                        isDraggingDock = false
                    }
                }
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: theme.accent)
    }
}


@available(iOS 26.1, *)
private struct AppleMusicAccessoryMiniPlayer: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let track = appModel.playback.state.currentTrack {
            let compactInline = placement == .inline
            let state = appModel.playback.state
            let isPlaying = state.isPlaying
            let isBuffering = state.isBuffering
            let isFavorite = appModel.isFavorite(trackId: track.id)
            let artSize: CGFloat = compactInline ? 26 : 34
            let artCorner: CGFloat = compactInline ? 6 : 8
            let canvasActive = !appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled

            HStack(spacing: compactInline ? 8 : 10) {
                Group {
                    if canvasActive, let canvas = appModel.playback.canvasState.current {
                        CanvasVideoView(url: canvas.localSquareVideoURL ?? canvas.videoURL, isEnabled: true, fallbackURL: canvas.fallbackURL)
                            .frame(width: artSize, height: artSize)
                            .clipShape(RoundedRectangle(cornerRadius: artCorner, style: .continuous))
                    } else {
                        ArtworkImage(
                            url: track.artworkUrl,
                            cornerRadius: artCorner,
                            symbol: "music.note",
                            size: artSize
                        )
                    }
                }
                .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: isPlaying)

                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    playTogglePulse += 1
                    Task { await appModel.playback.togglePlayPause() }
                } label: {
                    ZStack {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: compactInline ? 17 : 19, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .opacity(isBuffering ? 0.22 : 1.0)
                        if isBuffering {
                            ProgressView()
                                .controlSize(.small)
                                .tint(theme.accentOnSurface)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")

                if !compactInline {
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
                }
            }
            .padding(.leading, compactInline ? 10 : 12)
            .padding(.trailing, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                appModel.isNowPlayingPresented = true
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
                            appModel.isNowPlayingPresented = true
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
                    appModel.isNowPlayingPresented = true
                } label: {
                    Label("Open Now Playing", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
        }
    }
}
