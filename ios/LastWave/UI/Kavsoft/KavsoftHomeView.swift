import SwiftUI


struct KavsoftHomeView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedFilter: HomeCategoryFilter = .all
    @State private var playPulse = 0

    var body: some View {
        let metrics = layout.metrics
        let picks = HomeFeedLogic.filteredPicks(appModel.quickPicks, filter: selectedFilter)
        let moods = HomeFeedLogic.filteredMoods(appModel.moodRadios, filter: selectedFilter)

        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                LastWaveHomeHeader(usesGlass: true)
                HomeFilterPillsRow(selection: $selectedFilter)
                HomeEditorialGreeting()
                HomeInfiniteRadioCard(playPulse: $playPulse)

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
                        LoadingShimmerCard(height: 170)
                        LoadingShimmerCard(height: 146)
                    }
                } else {
                    HomeQuickAccessSection(playPulse: $playPulse)
                    HomeMoodQuickChipsRow()
                    discoverSection(picks: picks)

                    if !moods.isEmpty && selectedFilter != .podcasts {
                        moodStationsGrid(moods: moods)
                    }

                    if !appModel.history.isEmpty && (selectedFilter == .all || selectedFilter == .music) {
                        recentListSection
                    }
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 22)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge(.bottom)
        .refreshable {
            await appModel.loadHome(force: true)
            await appModel.refreshLibrary()
        }
        .task(id: "kav-home-load") {
            await appModel.refreshLibrary()
            await appModel.loadHome()
            await appModel.refreshArtworkColors(
                for: appModel.playback.state.currentTrack,
                fallback: theme.meshColors(alpha: 0.92)
            )
        }
        .onChange(of: appModel.playback.state.currentTrack?.id) { _, _ in
            Task { @MainActor in
                await appModel.refreshArtworkColors(
                    for: appModel.playback.state.currentTrack,
                    fallback: theme.meshColors(alpha: 0.92)
                )
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: playPulse)
    }

    private func discoverSection(picks: [BrowseSection]) -> some View {
        let cardWidth: CGFloat = layout.metrics.isTablet ? 240 : 196
        let disableMotion = reduceMotion
        let handpickedTracks = Array(picks.flatMap(\.items).prefix(10))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedFilter == .podcasts ? "Podcasts" : "Discover")
                        .font(.system(.title3, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text(selectedFilter == .podcasts ? "Spoken shows & audio episodes" : "Handpicked tracks matched to your taste")
                        .font(.system(.caption, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 8)
                Button {
                    if selectedFilter == .podcasts {
                        appModel.selectedTab = .search
                        Task { @MainActor in await appModel.search(suggestion: "Podcasts") }
                    } else if let random = picks.randomElement() {
                        Task { @MainActor in await appModel.playSection(random) }
                    } else {
                        appModel.selectedTab = .search
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .frame(width: 38, height: 38)
                        .realLiquidGlass(in: Circle(), interactive: true, fallbackColor: theme.surface)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Circle())
                }
                .pressScaleFeedback(scale: 0.92)
                .accessibilityLabel("Explore Discover")
            }

            if selectedFilter == .podcasts && picks.isEmpty {
                EmptyStateCard(
                    symbol: "mic.fill",
                    title: "Browse Podcasts",
                    message: "Search shows, tech talks, and long-form episodes on YouTube Music.",
                    actionTitle: "Search Podcasts"
                ) {
                    appModel.selectedTab = .search
                    Task { @MainActor in await appModel.search(suggestion: "Podcasts") }
                }
            } else if !picks.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 14) {
                        ForEach(picks.prefix(8)) { section in
                            spotlightCard(section, width: cardWidth)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(disableMotion ? 1.0 : (phase.isIdentity ? 1.0 : 0.94))
                                        .opacity(phase.isIdentity ? 1.0 : 0.80)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)

                if !handpickedTracks.isEmpty {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(handpickedTracks.enumerated()), id: \.element.id) { index, track in
                            trackRow(track, index: index, list: handpickedTracks, source: "Discover")
                        }
                    }
                }
            } else {
                EmptyStateCard(
                    symbol: "music.note",
                    title: "Nothing here yet",
                    message: "Search for music or pull down to refresh.",
                    actionTitle: "Search"
                ) {
                    appModel.selectedTab = .search
                }
            }
        }
    }

    private func spotlightCard(_ section: BrowseSection, width: CGFloat) -> some View {
        Button {
            Task { @MainActor in await appModel.playSection(section) }
        } label: {
            ZStack(alignment: .bottomLeading) {
                ArtworkImage(
                    url: section.items.first?.artworkUrl,
                    cornerRadius: 22,
                    symbol: "music.note.list",
                    size: width
                )
                .frame(width: width, height: width * 0.78)
                .clipped()

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: .black.opacity(0.82), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text("\(section.items.count) tracks")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .realLiquidGlass(in: Circle(), variant: .clear, interactive: false, fallbackColor: Color.white.opacity(0.24))
                }
                .padding(14)
            }
            .frame(width: width, height: width * 0.78)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
            )
        }
        .pressScaleFeedback(scale: 0.96)
        .accessibilityLabel("\(section.title), \(section.items.count) tracks")
    }

    private func moodStationsGrid(moods: [BrowseSection]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Moods & Genres", subtitle: "Tap a station to stream")
            let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: layout.metrics.gridColumns)
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(Array(moods.enumerated()), id: \.element.id) { idx, mood in
                    Button {
                        Task { @MainActor in await appModel.playSection(mood) }
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(LinearGradient(colors: [swatchColor(idx), swatchColor(idx + 2).opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(height: 108)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(mood.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text("\(mood.items.count) tracks")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .padding(12)
                        }
                    }
                    .pressScaleFeedback(scale: 0.96)
                }
            }
        }
    }

    private var recentListSection: some View {
        let items = Array(appModel.history.prefix(6))
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Recently Played", subtitle: "\(appModel.history.count) tracks", actionTitle: "Library") {
                appModel.selectedTab = .library
            }
            LazyVStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                    trackRow(track, index: index, list: appModel.history, source: "Recently Played")
                }
            }
        }
    }

    private func trackRow(_ track: PlayableTrack, index: Int, list: [PlayableTrack], source: String) -> some View {
        TrackRow(
            track: track,
            index: index + 1,
            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
            isFavorite: appModel.isFavorite(trackId: track.id),
            onPlay: {
                Task { @MainActor in await appModel.play(track: track, in: list, source: source) }
            },
            onFavorite: {
                Task { @MainActor in await appModel.toggleFavorite(for: track) }
            },
            onMore: {
                appModel.playback.enqueueNext(track)
                appModel.showToast("“\(track.title)” plays next")
            }
        )
        .contextMenu {
            Button {
                appModel.playback.enqueueNext(track)
                appModel.showToast("“\(track.title)” plays next")
            } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button {
                appModel.playback.enqueueEnd(track)
                appModel.showToast("Added “\(track.title)” to queue")
            } label: {
                Label("Add to Queue", systemImage: "text.badge.plus")
            }
        }
    }

    private func swatchColor(_ idx: Int) -> Color {
        let palette: [Color] = [
            Color(hex: 0x3A3668), Color(hex: 0x1D5C63), Color(hex: 0x6A3059),
            Color(hex: 0x2F4858), Color(hex: 0x5C4033), Color(hex: 0x274E42)
        ]
        return palette[idx % palette.count]
    }
}