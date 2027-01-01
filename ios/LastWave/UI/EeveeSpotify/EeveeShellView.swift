import SwiftUI
import UIKit


struct EeveeShellView: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Namespace private var tabNS
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: EeveeColors { EeveeColors(theme: theme) }
    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }
    private var albumTint: Color? { colors.albumTint(from: appModel.artworkMeshColors) }
    private var isBottomMiniPlayer: Bool { MiniPlayerLayoutPreferencesStore.shared.config.placement == .bottom }

    private var usesSystemTabBar: Bool {
        if #available(iOS 26.1, *) {
            return UIDevice.current.userInterfaceIdiom == .phone
        }
        return false
    }

    private var fallbackClearance: CGFloat {
        let mini: CGFloat = (isBottomMiniPlayer && currentTrack != nil) ? 70 : 0
        return mini + 76
    }

    var body: some View {
        @Bindable var model = appModel
        return ZStack(alignment: .bottom) {
            if #available(iOS 26.1, *), usesSystemTabBar {
                systemBarShell
            } else {
                floatingGlassShell
            }

            if !isBottomMiniPlayer, !appModel.isNowPlayingPresented, currentTrack != nil {
                AdaptiveMiniPlayerDock()
                    .zIndex(15)
            }
        }
        .fullScreenCover(isPresented: $model.isNowPlayingPresented, onDismiss: {
            appModel.flushPendingArtistRequest()
        }) {
            EeveePlayerView(namespace: namespace)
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
        .tint(theme.glassAdjustedForeground(for: (theme.autoAlbumArtColor && theme.dynamicArtworkAccent != nil) ? theme.accent : (albumTint ?? colors.spotifyGreen)))
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: isBottomMiniPlayer && currentTrack != nil && !appModel.isNowPlayingPresented) {
            EeveeAccessoryMiniPlayer(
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
            case .home: EeveeHomeView()
            case .search: EeveeSearchView()
            case .library: EeveeLibraryView()
            case .settings: SettingsView()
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


    private var floatingGlassShell: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                AppBackdrop()
                colors.background
            }
            .ignoresSafeArea(.all)

            Group {
                switch appModel.selectedTab {
                case .home: EeveeHomeView()
                case .search: EeveeSearchView()
                case .library: EeveeLibraryView()
                case .settings: SettingsView()
                }
            }

            if !appModel.isNowPlayingPresented {
                RealGlassContainer(spacing: 20) {
                    VStack(spacing: 8) {
                        if isBottomMiniPlayer, let track = currentTrack {
                            EeveeMiniPlayerRow(
                                track: track,
                                namespace: namespace,
                                compactInline: false,
                                playTogglePulse: $playTogglePulse,
                                skipPulse: $skipPulse
                            )
                            .frame(height: 60)
                            .frame(maxWidth: 560)
                            .eeveeLiquidGlass(in: Capsule(style: .continuous), albumTint: albumTint, interactive: true, fallback: colors.surface)
                            .realGlassEffectID("eeveeMini", in: tabNS)
                            .realGlassTransitionMatched()
                            .contentShape(Capsule())
                            .onTapGesture {
                                appModel.isNowPlayingPresented = true
                            }
                            .gesture(miniSwipeGesture)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        glassTabBar
                            .realGlassEffectID("eeveeDock", in: tabNS)
                            .realGlassTransitionMatched()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .zIndex(10)
            }
        }
        .environment(\.lastWaveBottomClearance, fallbackClearance)
    }

    private var glassTabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = appModel.selectedTab == tab
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { appModel.selectedTab = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? theme.glassAdjustedForeground(for: (theme.autoAlbumArtColor && theme.dynamicArtworkAccent != nil) ? theme.accent : (albumTint ?? colors.spotifyGreen)) : theme.glassUnselectedForeground)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(theme.glassAdjustedLensTint(for: (theme.autoAlbumArtColor && theme.dynamicArtworkAccent != nil) ? theme.accent : (albumTint ?? colors.spotifyGreen)).opacity(theme.isDark ? 0.28 : 0.22))
                                .matchedGeometryEffect(id: "eeveeTabHighlight", in: tabNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: 500)
        .eeveeLiquidGlass(in: Capsule(style: .continuous), albumTint: albumTint, interactive: true, fallback: colors.surface)
    }

    private var miniSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dy) > abs(dx), dy < -28 {
                    appModel.isNowPlayingPresented = true
                } else if dx < -54 {
                    skipPulse += 1
                    Task { await appModel.playback.skipNext() }
                } else if dx > 54 {
                    skipPulse += 1
                    Task { await appModel.playback.skipPrevious() }
                }
            }
    }
}

@available(iOS 26.1, *)
private struct EeveeAccessoryMiniPlayer: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let track = appModel.playback.state.currentTrack {
            EeveeMiniPlayerRow(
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

private struct EeveeMiniPlayerRow: View {
    let track: PlayableTrack
    let namespace: Namespace.ID
    let compactInline: Bool
    var isSystemAccessory: Bool = false
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let artworkBreathingRoom: CGFloat = 4

    var body: some View {
        let state = appModel.playback.state
        let c = EeveeColors(theme: theme)
        let coverSide: CGFloat = isSystemAccessory ? (compactInline ? 26 : 34) : (compactInline ? 34 : 44)
        let coverCorner: CGFloat = isSystemAccessory ? (compactInline ? 6 : 8) : 12
        let canvasActive = !appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let duration = max(state.durationMs, 1)
        let progress = CGFloat(min(max(Double(state.positionMs) / Double(duration), 0), 1))

        HStack(spacing: 10) {
            Group {
                if canvasActive, let canvas = appModel.playback.canvasState.current {
                    CanvasVideoView(url: canvas.localSquareVideoURL ?? canvas.videoURL, isEnabled: true, fallbackURL: canvas.fallbackURL)
                        .frame(width: coverSide, height: coverSide)
                        .clipShape(RoundedRectangle(cornerRadius: coverCorner, style: .continuous))
                } else {
                    ArtworkImage(url: track.artworkUrl, cornerRadius: coverCorner, symbol: "music.note", size: coverSide)
                }
            }
            .padding(.vertical, (compactInline || isSystemAccessory) ? 0 : artworkBreathingRoom)
            .modifier(EeveeConditionalMatchedArtwork(active: !isSystemAccessory, namespace: namespace))

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(c.primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(c.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                playTogglePulse += 1
                Task { await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: compactInline ? 17 : 19, weight: .bold))
                        .foregroundStyle(c.primary)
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
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(c.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .pressScaleFeedback(scale: 0.90)
                .accessibilityLabel("Next")
            }
        }
        .padding(.leading, isSystemAccessory ? (compactInline ? 10 : 12) : (compactInline ? 6 : 10))
        .padding(.trailing, isSystemAccessory ? 8 : (compactInline ? 6 : 10))
        .overlay(alignment: .bottom) {
            if !compactInline {
                GeometryReader { proxy in
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.85))
                                .frame(width: max(0, proxy.size.width * progress))
                        }
                }
                .frame(height: 2)
                .padding(.horizontal, 24)
                .padding(.bottom, 3)
                .accessibilityHidden(true)
            }
        }
    }
}
private struct EeveeConditionalMatchedArtwork: ViewModifier {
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