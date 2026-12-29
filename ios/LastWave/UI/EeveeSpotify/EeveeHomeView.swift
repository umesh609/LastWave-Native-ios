import SwiftUI

// MARK: - EeveeSpotify Home

struct EeveeHomeView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case music = "Music"
        case offline = "Offline"
        var id: String { rawValue }
    }

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance

    @State private var filter: Filter = .all
    @State private var showEqualizerSheet = false

    private var colors: EeveeColors { EeveeColors(theme: theme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                topBar
                shortcutGrid

                if filter == .offline {
                    offlineSection
                } else {
                    if let error = appModel.homeError, appModel.quickPicks.isEmpty, appModel.moodRadios.isEmpty {
                        ErrorBanner(
                            message: error,
                            title: error.lowercased().contains("didn’t return") ? "No picks right now" : "Couldn’t reach YouTube Music",
                            systemImage: error.lowercased().contains("didn’t return") ? "music.note" : "wifi.slash",
                            retryTitle: "Retry"
                        ) {
                            Task { @MainActor in await appModel.loadHome(force: true) }
                        }
                    }

                    if appModel.isHomeLoading && appModel.quickPicks.isEmpty && appModel.moodRadios.isEmpty {
                        VStack(spacing: 12) {
                            LoadingShimmerCard(height: 120)
                            LoadingShimmerCard(height: 180)
                        }
                    }

                    ForEach(Array(appModel.quickPicks.prefix(3))) { section in
                        carouselSection(section)
                    }

                    if filter == .all {
                        ForEach(Array(appModel.moodRadios.prefix(3))) { section in
                            carouselSection(section)
                        }
                    }

                    if !appModel.history.isEmpty {
                        recentlyPlayedCarousel
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 14)
            .frame(maxWidth: layout.metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "eevee-home-load") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await appModel.refreshArtworkColors(
                for: appModel.playback.state.currentTrack,
                fallback: theme.meshColors(alpha: 0.95)
            )
        }
        .sheet(isPresented: $showEqualizerSheet) {
            EqualizerView()
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                appModel.selectedTab = .settings
            } label: {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(colors.primary)
                    .frame(width: 44, height: 44)
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Settings")

            ForEach(Filter.allCases) { f in
                let active = filter == f
                Button {
                    filter = f
                } label: {
                    Text(f.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(active ? .black : colors.primary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(active ? colors.spotifyGreen : colors.chip, in: Capsule())
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)

            Button {
                showEqualizerSheet = true
            } label: {
                Image(systemName: "slider.vertical.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(colors.primary)
                    .frame(width: 44, height: 44)
                    .background(colors.chip, in: Circle())
            }
            .pressScaleFeedback(scale: 0.92)
            .accessibilityLabel("Equalizer and Effects")
        }
    }

    private var shortcutGrid: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: max(2, layout.metrics.gridColumns))
        return LazyVGrid(columns: cols, spacing: 8) {
            shortcutTile(title: "Liked Songs", symbol: "heart.fill", tint: Color(hex: 0x5B35F5), artworkUrl: appModel.favorites.first?.artworkUrl) {
                if !appModel.favorites.isEmpty { Task { @MainActor in await appModel.playFavorites() } }
                else { appModel.selectedTab = .library }
            }
            shortcutTile(title: "Downloads", symbol: "arrow.down.circle.fill", tint: colors.spotifyGreen, artworkUrl: appModel.downloads.first?.artworkUrl) {
                if let first = appModel.downloads.first { Task { @MainActor in await appModel.play(track: first, in: appModel.downloads, source: "Downloads") } }
                else { filter = .offline }
            }
            shortcutTile(title: "History", symbol: "clock.fill", tint: Color(hex: 0x2D548A), artworkUrl: appModel.history.first?.artworkUrl) {
                if let first = appModel.history.first { Task { @MainActor in await appModel.play(track: first, in: appModel.history, source: "History") } }
                else { appModel.selectedTab = .library }
            }
            shortcutTile(title: "Quick Picks", symbol: "bolt.horizontal.fill", tint: Color(hex: 0x148A08), artworkUrl: appModel.quickPicks.first?.items.first?.artworkUrl) {
                if let section = appModel.quickPicks.first { Task { @MainActor in await appModel.playSection(section) } }
                else { Task { @MainActor in await appModel.loadHome(force: true) } }
            }
        }
    }

    private func shortcutTile(title: String, symbol: String, tint: Color, artworkUrl: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let artworkUrl {
                    ArtworkImage(url: artworkUrl, cornerRadius: 0, symbol: symbol, size: 54)
                        .frame(width: 54, height: 54)
                } else {
                    ZStack {
                        tint
                        Image(systemName: symbol)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 54, height: 54)
                }

                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(colors.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 4)
            }
            .frame(height: 54)
            .background(colors.shortcutTile, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .pressScaleFeedback(scale: 0.97)
    }

    private func carouselSection(_ section: BrowseSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(section.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(colors.primary)
                Spacer()
                Button("Play all") {
                    Task { @MainActor in await appModel.playSection(section) }
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(colors.spotifyGreenTextOnDark)
            }

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(section.items.prefix(12).enumerated()), id: \.element.id) { idx, track in
                        Button {
                            Task { @MainActor in await appModel.playSection(section, startIndex: idx) }
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                ArtworkImage(url: track.artworkUrl, cornerRadius: 8, symbol: "music.note", size: 144)
                                Text(track.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(colors.primary)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(colors.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 144, alignment: .leading)
                        }
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var recentlyPlayedCarousel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Jump back in")
                .font(.title3.weight(.bold))
                .foregroundStyle(colors.primary)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(appModel.history.prefix(10))) { track in
                        Button {
                            Task { @MainActor in await appModel.play(track: track, in: appModel.history, source: "Jump back in") }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkImage(url: track.artworkUrl, cornerRadius: 6, symbol: "music.note", size: 112)
                                Text(track.title)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(colors.primary)
                                    .lineLimit(1)
                            }
                            .frame(width: 112, alignment: .leading)
                        }
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var offlineSection: some View {
        if appModel.downloads.isEmpty {
            EmptyStateCard(
                symbol: "arrow.down.circle",
                title: "No offline tracks",
                message: "Download songs or playlists to listen without internet."
            )
        } else {
            LazyVStack(spacing: 6) {
                ForEach(Array(appModel.downloads.enumerated()), id: \.element.id) { idx, track in
                    let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                    TrackRow(
                        track: track,
                        index: idx + 1,
                        isCurrent: isCurrent,
                        isPlaying: isCurrent && appModel.playback.state.isPlaying,
                        isFavorite: appModel.isFavorite(trackId: track.id),
                        onPlay: { Task { @MainActor in await appModel.play(track: track, in: appModel.downloads, source: "Offline") } },
                        onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } }
                    )
                }
            }
        }
    }
}