import SwiftUI

struct AdaptiveMiniPlayerDock: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var circleDragOffset: CGSize = .zero
    @State private var isDraggingCircle = false
    @State private var edgeSwipeOffset: CGSize = .zero

    private var store: MiniPlayerLayoutPreferencesStore {
        MiniPlayerLayoutPreferencesStore.shared
    }

    private var config: MiniPlayerLayoutConfig {
        store.config
    }

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    private var dockTint: Color {
        switch theme.uiStyle {
        case .eeveeSpotify:
            let eevee = EeveeColors(theme: theme)
            return eevee.albumTint(from: appModel.artworkMeshColors) ?? eevee.spotifyGreen
        case .waves:
            return WavesColors(theme: theme).primary
        case .appleMusic, .kavsoft:
            return theme.accent
        }
    }

    private var dockForeground: Color {
        switch theme.uiStyle {
        case .waves:
            return WavesColors(theme: theme).primary
        case .appleMusic, .kavsoft, .eeveeSpotify:
            return theme.primaryText
        }
    }

    private var progressFraction: Double {
        let duration = max(playbackState.durationMs, 1)
        return min(max(Double(playbackState.positionMs) / Double(duration), 0), 1)
    }

    var body: some View {
        if !appModel.isNowPlayingPresented, let track = currentTrack {
            switch config.placement {
            case .bottom:
                EmptyView()
            case .leadingEdge:
                sideDockContainer(track: track, isLeading: true)
            case .trailingEdge:
                sideDockContainer(track: track, isLeading: false)
            case .floatingCircle:
                floatingCircleContainer(track: track)
            }
        }
    }

    private func sideDockContainer(track: PlayableTrack, isLeading: Bool) -> some View {
        GeometryReader { proxy in
            let safeTop = proxy.safeAreaInsets.top
            let safeBottom = proxy.safeAreaInsets.bottom
            let safeLeading = proxy.safeAreaInsets.leading
            let safeTrailing = proxy.safeAreaInsets.trailing
            let pillWidth: CGFloat = 56
            let pillHeight: CGFloat = config.showSideControls ? 186 : 100
            let minY = max(safeTop + 62, 110)
            let maxY = max(minY + 12, proxy.size.height - safeBottom - 94 - pillHeight)
            let targetY = min(max(proxy.size.height * 0.56 - pillHeight * 0.5, minY), maxY)
            let targetX = isLeading
                ? (safeLeading + 8)
                : max(8, proxy.size.width - safeTrailing - 8 - pillWidth)

            ZStack(alignment: .topLeading) {
                sideDockPill(track: track, isLeading: isLeading, width: pillWidth)
                    .offset(x: targetX + edgeSwipeOffset.width, y: targetY + edgeSwipeOffset.height * 0.25)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea(.keyboard)
    }

    private func sideDockPill(track: PlayableTrack, isLeading: Bool, width: CGFloat) -> some View {
        let isPlaying = playbackState.isPlaying
        let isBuffering = playbackState.isBuffering
        let shape = Capsule(style: .continuous)

        return VStack(spacing: 2) {
            Button {
                openNowPlaying()
            } label: {
                ZStack {
                    ArtworkImage(url: track.artworkUrl, cornerRadius: 21, symbol: "music.note", size: 42)
                        .clipShape(Circle())
                    if config.showProgressRing {
                        Circle()
                            .stroke(dockForeground.opacity(0.16), lineWidth: 2.5)
                            .frame(width: 46, height: 46)
                        Circle()
                            .trim(from: 0, to: progressFraction)
                            .stroke(dockTint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 46, height: 46)
                    }
                }
                .frame(width: 46, height: 46)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Now playing: \(track.title) by \(track.artist)")
            .accessibilityHint("Double tap to open Now Playing")

            if config.showSideControls {
                Button {
                    Task { @MainActor in await appModel.playback.skipPrevious() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(dockForeground.opacity(0.88))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pressScaleFeedback(scale: 0.88)
                .accessibilityLabel("Previous Track")
            }

            Button {
                Task { @MainActor in await appModel.playback.togglePlayPause() }
            } label: {
                ZStack {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(dockForeground)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .opacity(isBuffering ? 0.25 : 1.0)
                    if isBuffering {
                        ProgressView()
                            .controlSize(.small)
                            .tint(dockTint)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pressScaleFeedback(scale: 0.88)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")

            if config.showSideControls {
                Button {
                    Task { @MainActor in await appModel.playback.skipNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(dockForeground.opacity(0.88))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pressScaleFeedback(scale: 0.88)
                .accessibilityLabel("Next Track")
            }
        }
        .padding(.vertical, 6)
        .frame(width: width)
        .modifier(AdaptiveDockSurfaceModifier(shape: shape, tint: dockTint))
        .contentShape(shape)
        .gesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let inward = isLeading ? max(0, dx) : min(0, dx)
                    edgeSwipeOffset = CGSize(width: inward * 0.25, height: dy * 0.16)
                }
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        edgeSwipeOffset = .zero
                    }
                    if isLeading ? (dx > 40 && abs(dx) > abs(dy)) : (dx < -40 && abs(dx) > abs(dy)) {
                        openNowPlaying()
                    } else if dy < -42 && abs(dy) > abs(dx) {
                        Task { @MainActor in await appModel.playback.skipNext() }
                    } else if dy > 42 && abs(dy) > abs(dx) {
                        Task { @MainActor in await appModel.playback.skipPrevious() }
                    }
                }
        )
        .contextMenu {
            miniPlayerContextMenu(track: track)
        }
    }

    private func floatingCircleContainer(track: PlayableTrack) -> some View {
        GeometryReader { proxy in
            let bubbleSize: CGFloat = 56
            let safeTop = proxy.safeAreaInsets.top
            let safeBottom = proxy.safeAreaInsets.bottom
            let safeLeading = proxy.safeAreaInsets.leading
            let safeTrailing = proxy.safeAreaInsets.trailing

            let minX = safeLeading + 10
            let maxX = max(minX, proxy.size.width - safeTrailing - 10 - bubbleSize)
            let minY = max(safeTop + 56, 100)
            let maxY = max(minY + 12, proxy.size.height - safeBottom - 92 - bubbleSize)

            let baseX = config.circleEdge == .leading ? minX : maxX
            let baseY = minY + (maxY - minY) * CGFloat(config.circleVerticalFraction)
            let liveX = min(max(baseX + circleDragOffset.width, minX - 4), maxX + 4)
            let liveY = min(max(baseY + circleDragOffset.height, minY - 6), maxY + 6)

            ZStack(alignment: .topLeading) {
                floatingCircleBubble(track: track, size: bubbleSize)
                    .scaleEffect((isDraggingCircle && !reduceMotion) ? 1.08 : 1.0)
                    .offset(x: liveX, y: liveY)
                    .animation(reduceMotion || isDraggingCircle ? nil : ExpressiveMotion.spring, value: config.circleEdge)
                    .animation(reduceMotion || isDraggingCircle ? nil : ExpressiveMotion.spring, value: config.circleVerticalFraction)
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                isDraggingCircle = true
                                circleDragOffset = value.translation
                            }
                            .onEnded { value in
                                let finalCenterX = (baseX + value.predictedEndTranslation.width * 0.35 + value.translation.width * 0.65) + bubbleSize * 0.5
                                let finalY = baseY + value.translation.height
                                let clampedY = min(max(finalY, minY), maxY)
                                let nextEdge: MiniPlayerEdge = finalCenterX < proxy.size.width * 0.5 ? .leading : .trailing
                                let span = max(maxY - minY, 1)
                                let nextFraction = Double((clampedY - minY) / span)
                                withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                                    isDraggingCircle = false
                                    circleDragOffset = .zero
                                    store.updateCirclePosition(edge: nextEdge, verticalFraction: nextFraction)
                                }
                            }
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea(.keyboard)
    }

    private func floatingCircleBubble(track: PlayableTrack, size: CGFloat) -> some View {
        let isPlaying = playbackState.isPlaying
        let isBuffering = playbackState.isBuffering
        let shape = Circle()

        return Button {
            openNowPlaying()
        } label: {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    ArtworkImage(url: track.artworkUrl, cornerRadius: size / 2, symbol: "music.note", size: size - 8)
                        .clipShape(shape)

                    if config.showProgressRing {
                        Circle()
                            .stroke(dockForeground.opacity(0.18), lineWidth: 3)
                            .frame(width: size - 3, height: size - 3)
                        Circle()
                            .trim(from: 0, to: progressFraction)
                            .stroke(
                                LinearGradient(
                                    colors: [dockTint, theme.accentSecondary],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                style: StrokeStyle(lineWidth: 3, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: size - 3, height: size - 3)
                    }
                }
                .frame(width: size, height: size)
                .modifier(AdaptiveDockSurfaceModifier(shape: shape, tint: dockTint))

                ZStack {
                    Circle()
                        .fill(dockTint)
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(theme.background, lineWidth: 1.5))
                    if isBuffering {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(dockTint.contrastingForeground)
                    } else if isPlaying {
                        PlayingBarsView(isAnimating: true, color: dockTint.contrastingForeground, barCount: 3)
                            .scaleEffect(0.55)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(dockTint.contrastingForeground)
                    }
                }
                .offset(x: 2, y: 2)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pressScaleFeedback(scale: 0.93)
        .contextMenu {
            miniPlayerContextMenu(track: track)
        }
        .accessibilityLabel("Floating player: \(track.title) by \(track.artist)")
        .accessibilityHint("Double tap to open Now Playing, drag to snap to another edge, hold for playback controls")
    }

    @ViewBuilder
    private func miniPlayerContextMenu(track: PlayableTrack) -> some View {
        let isFav = appModel.isFavorite(trackId: track.id)
        let isPlaying = playbackState.isPlaying

        Button {
            Task { @MainActor in await appModel.playback.togglePlayPause() }
        } label: {
            Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
        }

        Button {
            Task { @MainActor in await appModel.playback.skipNext() }
        } label: {
            Label("Next Track", systemImage: "forward.fill")
        }

        Button {
            Task { @MainActor in await appModel.playback.skipPrevious() }
        } label: {
            Label("Previous Track", systemImage: "backward.fill")
        }

        Button {
            Task { @MainActor in await appModel.toggleFavorite(for: track) }
        } label: {
            Label(isFav ? "Remove from Favorites" : "Add to Favorites", systemImage: isFav ? "heart.slash" : "heart")
        }

        Button {
            openNowPlaying()
        } label: {
            Label("Open Now Playing", systemImage: "arrow.up.left.and.arrow.down.right")
        }

        Menu {
            ForEach(MiniPlayerPlacement.allCases) { placement in
                Button {
                    withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
                        store.setPlacement(placement)
                    }
                } label: {
                    if config.placement == placement {
                        Label(placement.displayName, systemImage: "checkmark")
                    } else {
                        Label(placement.displayName, systemImage: placement.systemImage)
                    }
                }
            }
        } label: {
            Label("Mini-Player Position", systemImage: "rectangle.3.group")
        }
    }

    private func openNowPlaying() {
        withAnimation(reduceMotion ? nil : ExpressiveMotion.spring) {
            appModel.isNowPlayingPresented = true
        }
    }
}

private struct AdaptiveDockSurfaceModifier<DockShape: InsettableShape>: ViewModifier {
    let shape: DockShape
    let tint: Color

    @Environment(ThemeController.self) private var theme
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if theme.uiStyle == .waves {
            let wavesSurface = WavesArtworkColors(meshColors: appModel.artworkMeshColors)
                .surface(for: colorScheme, amoled: theme.isPureBlack)
            content
                .background(shape.fill(wavesSurface))
                .overlay(shape.strokeBorder(theme.hairlineBorder, lineWidth: 0.8))
                .shadow(color: .black.opacity(colorScheme == .light ? 0.14 : 0.34), radius: 12, x: 0, y: 5)
        } else {
            let fallback = reduceTransparency
                ? theme.surface
                : theme.surface.opacity(theme.isDark ? 0.78 : 0.88)
            content
                .realLiquidGlass(
                    in: shape,
                    variant: .regular,
                    tint: tint,
                    tintOpacity: 0.16,
                    interactive: true,
                    fallbackColor: fallback
                )
                .overlay(
                    shape.strokeBorder(
                        Color.white.opacity(theme.isDark ? 0.22 : 0.42),
                        lineWidth: 0.75
                    )
                )
                .shadow(color: .black.opacity(theme.isDark ? 0.36 : 0.16), radius: 14, x: 0, y: 6)
        }
    }
}