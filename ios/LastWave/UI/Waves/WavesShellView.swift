import SwiftUI
import UIKit


struct WavesShellView: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Namespace private var dockNS
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showStatsSheet = false

    private var colors: WavesColors { WavesColors(theme: theme) }
    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }
    private var isBottomMiniPlayer: Bool { MiniPlayerLayoutPreferencesStore.shared.config.placement == .bottom }

    private var usesSystemBar: Bool {
        if #available(iOS 26.1, *) {
            return UIDevice.current.userInterfaceIdiom == .phone
        }
        return false
    }

    private var fallbackClearance: CGFloat {
        let mini: CGFloat = (isBottomMiniPlayer && currentTrack != nil) ? 72 : 0
        return mini + 76
    }

    var body: some View {
        @Bindable var model = appModel
        return ZStack(alignment: .bottom) {
            if #available(iOS 26.1, *), usesSystemBar {
                systemBarShell
            } else {
                fallbackShell
            }

            if !isBottomMiniPlayer, !appModel.isNowPlayingPresented, currentTrack != nil {
                AdaptiveMiniPlayerDock()
                    .zIndex(15)
            }
        }
        .fullScreenCover(isPresented: $model.isNowPlayingPresented, onDismiss: {
            appModel.flushPendingArtistRequest()
        }) {
            WavesPlayerView(namespace: namespace)
        }
        .sheet(isPresented: $showStatsSheet) {
            WavesStatsView()
        }
    }


    @available(iOS 26.1, *)
    private var systemBarShell: some View {
        @Bindable var model = appModel
        return TabView(selection: $model.selectedTab) {
            tabPage(for: .home)
            tabPage(for: .search)
            tabPage(for: .library)
            tabPage(for: .settings)
        }
        .tint((theme.autoAlbumArtColor && theme.dynamicArtworkAccent != nil) ? theme.glassSelectedForeground : colors.primary)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: isBottomMiniPlayer && currentTrack != nil && !appModel.isNowPlayingPresented) {
            WavesAccessoryMiniPlayer(
                namespace: namespace,
                playTogglePulse: $playTogglePulse,
                skipPulse: $skipPulse
            )
        }
        .background { AppBackdrop().ignoresSafeArea(.all) }
        .environment(\.lastWaveBottomClearance, (isBottomMiniPlayer && currentTrack != nil) ? (layout.metrics.miniPlayerHeight + 36) : 36)
    }

    private func tabPage(for tab: AppTab) -> some View {
        Group {
            switch tab {
            case .home:
                WavesHomeView(onOpenStats: { showStatsSheet = true })
            case .search:
                WavesSearchView(onOpenStats: { showStatsSheet = true })
            case .library:
                WavesLibraryView(onOpenStats: { showStatsSheet = true })
            case .settings:
                SettingsView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if tab == .settings {
                AppBackdrop().ignoresSafeArea(.all)
            } else {
                ZStack {
                    AppBackdrop()
                    colors.background
                }
                .ignoresSafeArea(.all)
            }
        }
        .tabItem { Label(tab.title, systemImage: tab.symbol) }
        .tag(tab)
    }


    private var fallbackShell: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                AppBackdrop()
                colors.background
            }
            .ignoresSafeArea(.all)

            Group {
                switch appModel.selectedTab {
                case .home:
                    WavesHomeView(onOpenStats: { showStatsSheet = true })
                case .search:
                    WavesSearchView(onOpenStats: { showStatsSheet = true })
                case .library:
                    WavesLibraryView(onOpenStats: { showStatsSheet = true })
                case .settings:
                    SettingsView()
                }
            }

            if !appModel.isNowPlayingPresented {
                RealGlassContainer(spacing: 18) {
                    VStack(spacing: 8) {
                        if isBottomMiniPlayer, let track = currentTrack {
                            let surface = WavesArtworkColors(meshColors: appModel.artworkMeshColors).surface(for: scheme, amoled: theme.isPureBlack)
                            WavesMiniPlayerContent(
                                track: track,
                                namespace: namespace,
                                compactInline: false,
                                playTogglePulse: $playTogglePulse,
                                skipPulse: $skipPulse
                            )
                            .frame(height: 64)
                            .frame(maxWidth: 560)
                            .wavesLiquidGlass(or: surface)
                            .realGlassEffectID("wavesMini", in: dockNS)
                            .realGlassTransitionMatched()
                            .contentShape(Capsule())
                            .onTapGesture {
                                appModel.isNowPlayingPresented = true
                            }
                            .gesture(miniSwipeGesture)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        dockPill
                            .realGlassEffectID("wavesDock", in: dockNS)
                            .realGlassTransitionMatched()
                    }
                }
                .padding(.horizontal, WavesMetrics.margin)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .zIndex(10)
            }
        }
        .environment(\.lastWaveBottomClearance, fallbackClearance)
    }

    private var dockPill: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let isOn = appModel.selectedTab == tab
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(extraBounce: 0.1)) {
                        appModel.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 19, weight: .semibold))
                        if isOn {
                            Text(tab.title)
                                .wavesFont(.button)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(isOn ? ((theme.autoAlbumArtColor && theme.dynamicArtworkAccent != nil) ? theme.glassSelectedForeground : colors.primary) : theme.glassUnselectedForeground)
                    .padding(.horizontal, isOn ? 18 : 0)
                    .frame(minWidth: 56, minHeight: 48)
                    .background {
                        if isOn {
                            Capsule(style: .continuous)
                                .fill((theme.autoAlbumArtColor && theme.dynamicArtworkAccent != nil) ? theme.glassSelectedLensTint.opacity(theme.isDark ? 0.28 : 0.20) : colors.primary.opacity(0.10))
                                .matchedGeometryEffect(id: "wavesDockSelection", in: dockNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(6)
        .wavesLiquidGlass(or: colors.card)
    }

    private var miniSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 18)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx), dy < -24 {
                    appModel.isNowPlayingPresented = true
                } else if dx < -56 {
                    skipPulse += 1
                    Task { await appModel.playback.skipNext() }
                } else if dx > 56 {
                    skipPulse += 1
                    Task { await appModel.playback.skipPrevious() }
                }
            }
    }
}

@available(iOS 26.1, *)
private struct WavesAccessoryMiniPlayer: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let track = appModel.playback.state.currentTrack {
            WavesMiniPlayerContent(
                track: track,
                namespace: namespace,
                compactInline: placement == .inline,
                isSystemAccessory: true,
                playTogglePulse: $playTogglePulse,
                skipPulse: $skipPulse
            )
            .contentShape(Rectangle())
            .onTapGesture {
                appModel.isNowPlayingPresented = true
            }
        }
    }
}

private struct WavesMiniPlayerContent: View {
    let track: PlayableTrack
    let namespace: Namespace.ID
    let compactInline: Bool
    var isSystemAccessory: Bool = false
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = appModel.playback.state
        let c = WavesColors(theme: theme)
        let coverSide: CGFloat = isSystemAccessory ? (compactInline ? 26 : 34) : (compactInline ? 34 : 48)
        let coverCorner: CGFloat = isSystemAccessory ? (compactInline ? 6 : 8) : coverSide / 2
        let canvasActive = !appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let duration = max(state.durationMs, 1)
        let progress = CGFloat(min(max(Double(state.positionMs) / Double(duration), 0), 1))

        HStack(spacing: 4) {
            HStack(spacing: isSystemAccessory ? 10 : 12) {
                Group {
                    if canvasActive, let canvas = appModel.playback.canvasState.current {
                        CanvasVideoView(url: canvas.localSquareVideoURL ?? canvas.videoURL, isEnabled: true, fallbackURL: canvas.fallbackURL)
                            .frame(width: coverSide, height: coverSide)
                            .clipShape(RoundedRectangle(cornerRadius: coverCorner, style: .continuous))
                    } else {
                        ArtworkImage(url: track.artworkUrl, cornerRadius: coverCorner, symbol: "music.note", size: coverSide)
                    }
                }
                .modifier(ConditionalMatchedArtwork(active: !isSystemAccessory, namespace: namespace))

                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(c.primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(c.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                playTogglePulse += 1
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: compactInline ? 18 : 20))
                        .foregroundStyle(c.primary)
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(state.isBuffering ? 0 : 1)
                    if state.isBuffering { ProgressView().controlSize(.small) }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel(state.isPlaying ? "Pause" : "Play")

            if !compactInline {
                Button {
                    skipPulse += 1
                    Task { await appModel.playback.skipNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(c.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Next")
            }
        }
        .padding(.leading, isSystemAccessory ? (compactInline ? 10 : 12) : (compactInline ? 6 : 8))
        .padding(.trailing, 8)
        .overlay(alignment: .bottom) {
            if !compactInline {
                GeometryReader { proxy in
                    Capsule(style: .continuous)
                        .fill(c.primary.opacity(0.12))
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(c.primary.opacity(0.80))
                                .frame(width: max(0, proxy.size.width * progress))
                        }
                        .clipShape(Capsule(style: .continuous))
                }
                .frame(height: 2)
                .padding(.horizontal, 28)
                .padding(.bottom, 3)
                .accessibilityHidden(true)
            }
        }
    }
}
private struct ConditionalMatchedArtwork: ViewModifier {
    let active: Bool
    let namespace: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content.matchedGeometryEffect(id: "playerArtwork", in: namespace)
        } else {
            content
        }
    }
}