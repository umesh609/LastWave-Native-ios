import SwiftUI

// MARK: - Root Tab View

struct RootTabView: View {
    @Namespace private var playerNS

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(DevicePreferencesStore.self) private var devicePrefs
    @Environment(LastWaveAppModel.self) private var appModel

    @State private var syncCoordinator = DesktopPlaybackSyncCoordinator.shared

    private var playbackState: PlaybackState {
        appModel.playback.state
    }

    private var currentTrack: PlayableTrack? {
        playbackState.currentTrack
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Screen Level Dynamic Backdrop
            AppBackdrop(
                accentColors: appModel.artworkMeshColors.isEmpty ? nil : appModel.artworkMeshColors,
                transitionKey: appModel.selectedTab.rawValue + (currentTrack?.id ?? "")
            )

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
            .transition(.opacity.animation(.easeInOut(duration: 0.2)))
            .padding(.bottom, miniPlayerAndTabBarPadding)

            // Floating Pill Mini-Player & Bottom Tab Bar
            if !appModel.isNowPlayingPresented {
                VStack(spacing: 8) {
                    if currentTrack != nil {
                        miniPlayerPill
                            .padding(.horizontal, layout.metrics.screenPadding)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    bottomTabBar
                        .padding(.horizontal, layout.metrics.screenPadding)
                        .padding(.bottom, 8)
                }
            }

            // Full-Screen Now Playing Overlay
            if appModel.isNowPlayingPresented {
                NowPlayingView(namespace: playerNS)
                    .zIndex(100)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96)),
                        removal: .opacity.combined(with: .scale(scale: 0.96))
                    ))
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
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                        devicePrefs.markOnboardingComplete()
                    }
                })
                .zIndex(300)
                .transition(.opacity)
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .tint(theme.accent)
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
    }

    private var miniPlayerAndTabBarPadding: CGFloat {
        let miniHeight = currentTrack != nil ? layout.metrics.miniPlayerHeight + 12 : 0
        let barHeight: CGFloat = 64
        return miniHeight + barHeight + 16
    }

    // MARK: Mini-Player Pill

    private var miniPlayerPill: some View {
        Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                appModel.isNowPlayingPresented = true
            }
        } label: {
            HStack(spacing: 12) {
                // Miniature Artwork
                ArtworkImage(
                    url: currentTrack?.artworkUrl,
                    cornerRadius: 12,
                    symbol: "music.note",
                    size: layout.metrics.miniArtworkSize
                )
                .matchedGeometryEffect(id: "playerArtwork", in: playerNS)

                // Track Title & Artist
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentTrack?.title ?? "Not Playing")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)

                    Text(currentTrack?.artist ?? "LastWave")
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                // Favorite Heart Button
                if let track = currentTrack {
                    Button {
                        Task { await appModel.toggleFavorite(for: track) }
                    } label: {
                        Image(systemName: appModel.isFavorite(trackId: track.id) ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(appModel.isFavorite(trackId: track.id) ? Color.red : theme.primaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Favorite")
                }

                // Play / Pause Button
                Button {
                    Task { await appModel.playback.togglePlayPause() }
                } label: {
                    Image(systemName: playbackState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playbackState.isPlaying ? "Pause" : "Play")

                // Next Button
                Button {
                    Task { await appModel.playback.skipNext() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next Track")
            }
            .padding(.horizontal, 14)
            .frame(height: layout.metrics.miniPlayerHeight)
            .cardSurface(cornerRadius: layout.metrics.miniPlayerHeight / 2, tint: theme.accent, intensity: 0.85, elevation: 0.6)
            .matchedGeometryEffect(id: "playerSurface", in: playerNS)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Now Playing: \(currentTrack?.title ?? "None") by \(currentTrack?.artist ?? "None")")
    }

    // MARK: Bottom Floating Tab Bar

    private var bottomTabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = appModel.selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        appModel.selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 18, weight: isSelected ? .bold : .medium))
                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .bold : .medium, design: .rounded))
                    }
                    .foregroundStyle(isSelected ? theme.accent : theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .frame(height: 56)
        .cardSurface(cornerRadius: 28, tint: theme.accent, intensity: 0.9, elevation: 0.8)
    }
}
