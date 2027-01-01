import SwiftUI
import UIKit


private struct KavTabFrameKey: PreferenceKey {
    static let defaultValue: [AppTab: CGRect] = [:]
    static func reduce(value: inout [AppTab: CGRect], nextValue: () -> [AppTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct KavsoftShellView: View {
    let namespace: Namespace.ID
    @Binding var playTogglePulse: Int
    @Binding var skipPulse: Int

    @Namespace private var kavDockNS
    @Namespace private var kavMorphNS
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var tabFrames: [AppTab: CGRect] = [:]
    @State private var isDraggingDock = false
    @State private var dockDragX: CGFloat? = nil
    @State private var miniDragY: CGFloat = 0

    private let dockTabs: [AppTab] = [.home, .library, .settings]

    private var playbackState: PlaybackState { appModel.playback.state }
    private var currentTrack: PlayableTrack? { playbackState.currentTrack }
    private var isBottomMiniPlayer: Bool { MiniPlayerLayoutPreferencesStore.shared.config.placement == .bottom }

    private var bottomClearance: CGFloat {
        let mini: CGFloat = (isBottomMiniPlayer && currentTrack != nil) ? layout.metrics.miniPlayerHeight + 12 : 0
        return mini + 72 + 24
    }

    var body: some View {
        @Bindable var model = appModel
        return ZStack(alignment: .bottom) {
            AppBackdrop()
                .ignoresSafeArea(.all)

            Group {
                switch appModel.selectedTab {
                case .home:
                    KavsoftHomeView()
                case .search:
                    KavsoftSearchView()
                case .library:
                    KavsoftLibraryView()
                case .settings:
                    SettingsView()
                }
            }
            .transition(reduceMotion ? .opacity : .opacity.animation(.easeInOut(duration: 0.18)))

            if !appModel.isNowPlayingPresented {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: theme.background.opacity(0.72), location: 0.45),
                        .init(color: theme.background.opacity(0.95), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: (isBottomMiniPlayer && currentTrack != nil) ? 176 : 108)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .zIndex(9)

                RealGlassContainer(spacing: 16) {
                    VStack(spacing: 10) {
                        if isBottomMiniPlayer, let track = currentTrack {
                            kavsoftMiniPlayer(track: track)
                                .frame(maxWidth: 560)
                                .realGlassEffectID("kavMiniPlayer", in: kavDockNS)
                                .realGlassTransitionMatched()
                                .transition(.opacity)
                        }

                        HStack(spacing: 10) {
                            mainDockPill
                                .realGlassEffectID("kavMainDock", in: kavDockNS)

                            detachedSearchOrb
                                .realGlassEffectID("kavSearchOrb", in: kavDockNS)
                        }
                        .frame(maxWidth: 520)
                    }
                    .padding(.horizontal, max(layout.metrics.screenPadding, 14))
                    .padding(.bottom, 6)
                }
                .frame(maxWidth: .infinity)
                .zIndex(10)

                if !isBottomMiniPlayer, currentTrack != nil {
                    AdaptiveMiniPlayerDock()
                        .zIndex(15)
                }
            }

            if appModel.isNowPlayingPresented {
                KavsoftPlayerView(namespace: kavMorphNS)
                    .transition(.opacity)
                    .zIndex(50)
            }
        }
        .environment(\.lastWaveBottomClearance, bottomClearance)
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: appModel.isNowPlayingPresented)
        .sensoryFeedback(.selection, trigger: appModel.selectedTab)
        .onChange(of: appModel.isNowPlayingPresented) { wasPresented, isPresented in
            if wasPresented && !isPresented {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(240))
                    if !appModel.isNowPlayingPresented {
                        appModel.flushPendingArtistRequest()
                    }
                }
            }
        }
    }


    private var mainDockPill: some View {
        let lensTint = theme.glassSelectedLensTint
        let lensFallback = reduceTransparency
            ? theme.accent
            : lensTint.opacity(theme.isDark ? 0.30 : 0.22)
        let selectedFg = theme.glassAdjustedForeground(for: theme.accent, reduceTransparency: reduceTransparency)
        let unselectedFg = theme.glassUnselectedForeground

        return HStack(spacing: 4) {
            ForEach(dockTabs) { tab in
                let isSelected = appModel.selectedTab == tab
                Button {
                    guard appModel.selectedTab != tab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: isSelected ? 6 : 0) {
                        Image(systemName: dockSymbol(for: tab, isSelected: isSelected))
                            .font(.system(size: 17, weight: isSelected ? .semibold : .medium))
                            .symbolEffect(.bounce, value: reduceMotion ? false : isSelected)
                        if isSelected {
                            Text(tab.title)
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                                .fixedSize()
                                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
                        }
                    }
                    .foregroundStyle(isSelected ? selectedFg : unselectedFg)
                    .padding(.horizontal, isSelected ? 14 : 12)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Capsule(style: .continuous))
                }
                .pressScaleFeedback(scale: 0.95)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: KavTabFrameKey.self,
                            value: [tab: geo.frame(in: .named("KavDockSpace"))]
                        )
                    }
                )
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(alignment: .leading) {
            GeometryReader { trackGeo in
                if dockTabs.contains(appModel.selectedTab), let frame = tabFrames[appModel.selectedTab] {
                    let lensWidth = max(frame.width, 46)
                    let halfW = lensWidth / 2
                    let targetCenter = dockDragX ?? frame.midX
                    let clampedCenter = min(max(targetCenter, halfW + 6), max(trackGeo.size.width - halfW - 6, halfW + 6))
                    let offsetX = clampedCenter - halfW

                    Capsule(style: .continuous)
                        .fill(Color.clear)
                        .frame(width: lensWidth, height: max(frame.height, 42))
                        .realLiquidGlass(
                            in: Capsule(style: .continuous),
                            tint: lensTint,
                            tintOpacity: theme.isDark ? 0.32 : 0.24,
                            interactive: true,
                            fallbackColor: lensFallback
                        )
                        .realGlassEffectID("kavActiveLens", in: kavDockNS)
                        .scaleEffect(
                            x: (isDraggingDock && !reduceMotion) ? 1.06 : 1.0,
                            y: (isDraggingDock && !reduceMotion) ? 1.10 : 1.0
                        )
                        .offset(x: offsetX, y: (trackGeo.size.height - max(frame.height, 42)) / 2)
                        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: appModel.selectedTab)
                        .animation(reduceMotion ? nil : ExpressiveMotion.snappy, value: isDraggingDock)
                }
            }
        }
        .liquidGlassBar(
            cornerRadius: LastWaveRadius.dock,
            tint: theme.accent,
            tintOpacity: 0.12
        )
        .coordinateSpace(.named("KavDockSpace"))
        .onPreferenceChange(KavTabFrameKey.self) { frames in
            Task { @MainActor in
                tabFrames = frames
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named("KavDockSpace"))
                .onChanged { value in
                    if !isDraggingDock { isDraggingDock = true }
                    dockDragX = value.location.x
                    guard let hit = tabFrames.first(where: { dockTabs.contains($0.key) && $0.value.insetBy(dx: -8, dy: -8).contains(value.location) })?.key,
                          hit != appModel.selectedTab else { return }
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        appModel.selectedTab = hit
                    }
                }
                .onEnded { value in
                    if let hit = tabFrames.filter({ dockTabs.contains($0.key) }).min(by: { abs($0.value.midX - value.location.x) < abs($1.value.midX - value.location.x) })?.key,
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
    }


    private var detachedSearchOrb: some View {
        let isSearch = appModel.selectedTab == .search
        let lensTint = theme.glassSelectedLensTint
        let usesOpaqueAccent: Bool = {
            if reduceTransparency { return true }
            if #available(iOS 26, *) { return false }
            return true
        }()
        let fallback = isSearch ? (reduceTransparency ? theme.accent : lensTint.opacity(theme.isDark ? 0.30 : 0.22)) : theme.surface
        let fgColor: Color = isSearch
            ? theme.glassAdjustedForeground(for: theme.accent, reduceTransparency: usesOpaqueAccent)
            : theme.glassUnselectedForeground

        return Button {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                appModel.selectedTab = .search
            }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: isSearch ? .bold : .semibold))
                .foregroundStyle(fgColor)
                .symbolEffect(.bounce, value: reduceMotion ? false : isSearch)
                .frame(width: 56, height: 56)
                .realLiquidGlass(
                    in: Circle(),
                    tint: isSearch ? lensTint : nil,
                    tintOpacity: theme.isDark ? 0.32 : 0.24,
                    interactive: true,
                    fallbackColor: fallback
                )
                .scaleEffect((isSearch && !reduceMotion) ? 1.05 : 1.0)
                .contentShape(Circle())
        }
        .pressScaleFeedback(scale: 0.92)
        .accessibilityLabel("Search")
        .accessibilityAddTraits(isSearch ? .isSelected : [])
    }


    private func kavsoftMiniPlayer(track: PlayableTrack) -> some View {
        let isPlaying = playbackState.isPlaying
        let isBuffering = playbackState.isBuffering
        let isFavorite = appModel.isFavorite(trackId: track.id)
        let canvasActive = !appModel.isNowPlayingPresented && appModel.playback.canvasState.isEnabled && appModel.playback.canvasState.current != nil && !reduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let duration = max(playbackState.durationMs, 1)
        let progress = CGFloat(min(max(Double(playbackState.positionMs) / Double(duration), 0), 1))
        let artSize = layout.metrics.miniArtworkSize

        return HStack(spacing: 12) {
            Group {
                if canvasActive, let canvas = appModel.playback.canvasState.current {
                    CanvasVideoView(url: canvas.localSquareVideoURL ?? canvas.videoURL, isEnabled: true, fallbackURL: canvas.fallbackURL)
                        .frame(width: artSize, height: artSize)
                        .clipShape(RoundedRectangle(cornerRadius: LastWaveRadius.artworkThumb, style: .continuous))
                } else {
                    ArtworkImage(url: track.artworkUrl, cornerRadius: LastWaveRadius.artworkThumb, symbol: "music.note", size: artSize)
                }
            }
            .scaleEffect((isPlaying && !reduceMotion) ? 1.03 : 1.0)
            .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: isPlaying)
            .matchedGeometryEffect(id: "kavPlayerArtwork", in: kavMorphNS)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .matchedGeometryEffect(id: "kavPlayerTitle", in: kavMorphNS, properties: .position)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .matchedGeometryEffect(id: "kavPlayerArtist", in: kavMorphNS, properties: .position)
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
                .matchedGeometryEffect(id: "kavPlayerPlayPause", in: kavMorphNS, properties: .position)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .pressScaleFeedback(scale: 0.90)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")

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
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .frame(minHeight: layout.metrics.miniPlayerHeight)
        .overlay(alignment: .bottom) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.primaryText.opacity(0.10)).frame(height: 2.5)
                    Capsule()
                        .fill(LinearGradient(colors: [theme.accent, theme.accentSecondary], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, geo.size.width * progress), height: 2.5)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 1.5)
        }
        .background {
            Capsule(style: .continuous)
                .fill(theme.surface.opacity(theme.isDark ? 0.64 : 0.80))
        }
        .clipShape(Capsule(style: .continuous))
        .realLiquidGlass(in: Capsule(style: .continuous), tint: theme.accent, tintOpacity: 0.16, interactive: true)
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(theme.isDark ? 0.18 : 0.36), lineWidth: 0.7)
        )
        .matchedGeometryEffect(id: "kavPlayerCard", in: kavMorphNS)
        .contentShape(Capsule(style: .continuous))
        .scaleEffect(
            x: (miniDragY < 0 && !reduceMotion) ? max(0.97, 1.0 + miniDragY / 2400) : 1.0,
            y: (miniDragY < 0 && !reduceMotion) ? min(1.07, 1.0 - miniDragY / 600) : 1.0,
            anchor: .bottom
        )
        .offset(y: miniDragY < 0 ? -pow(-miniDragY, 0.78) * 1.4 : min(miniDragY * 0.22, 14))
        .animation(reduceMotion ? nil : ExpressiveMotion.spring, value: miniDragY == 0)
        .onTapGesture {
            withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                appModel.isNowPlayingPresented = true
            }
        }
        .gesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if abs(dy) > abs(dx) * 1.15 && dy < 0 {
                        miniDragY = dy
                    }
                }
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        miniDragY = 0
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

    private func dockSymbol(for tab: AppTab, isSelected: Bool) -> String {
        if isSelected { return tab.symbol }
        switch tab {
        case .home: return "house"
        case .search: return "magnifyingglass"
        case .library: return "square.stack"
        case .settings: return "gearshape"
        }
    }
}