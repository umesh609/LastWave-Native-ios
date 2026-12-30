import SwiftUI


struct KavsoftSearchView: View {
    private struct BentoCategory: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let startHex: UInt32
        let endHex: UInt32
    }

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searchFocused: Bool

    @State private var resultFilter: SearchResultFilter = .all
    @State private var pendingDownloadRemoval: PlayableTrack?

    private let categories: [BentoCategory] = [
        BentoCategory(id: "lofi", title: "Lo-Fi Beats", symbol: "moon.stars.fill", startHex: 0x4C3575, endHex: 0x271940),
        BentoCategory(id: "pop", title: "Pop Hits", symbol: "music.note", startHex: 0x1B6B93, endHex: 0x0F3D56),
        BentoCategory(id: "kpop", title: "K-Pop", symbol: "music.mic", startHex: 0xB83B5E, endHex: 0x6A1B33),
        BentoCategory(id: "synth", title: "Synthwave", symbol: "waveform", startHex: 0x3F2E56, endHex: 0x1B142B),
        BentoCategory(id: "jazz", title: "Late Night Jazz", symbol: "music.quarternote.3", startHex: 0x1F4E5F, endHex: 0x0E2B36),
        BentoCategory(id: "piano", title: "Piano Focus", symbol: "pianokeys", startHex: 0x2F5D62, endHex: 0x173539)
    ]

    private var filteredResults: [PlayableTrack] {
        switch resultFilter {
        case .all:
            return appModel.searchResults
        case .offline:
            let ids = Set(appModel.downloads.map(\.id))
            return appModel.searchResults.filter { ids.contains($0.id) }
        case .favorites:
            let ids = Set(appModel.favorites.map(\.id))
            return appModel.searchResults.filter { ids.contains($0.id) }
        }
    }

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Search")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text("Instant catalog search & offline filtering")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.top, 4)

                glassSearchPill

                if !appModel.hasSearched {
                    discoverBento
                } else {
                    resultsBody
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, bottomClearance + 16)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog(
            "Remove download?",
            isPresented: Binding(get: { pendingDownloadRemoval != nil }, set: { if !$0 { pendingDownloadRemoval = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove Download", role: .destructive) {
                let track = pendingDownloadRemoval
                pendingDownloadRemoval = nil
                if let track { Task { @MainActor in await appModel.removeDownload(track) } }
            }
            Button("Cancel", role: .cancel) { pendingDownloadRemoval = nil }
        }
    }

    private var glassSearchPill: some View {
        RealGlassContainer(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.accentOnSurface)

                TextField(
                    "Songs, artists, albums",
                    text: Binding(
                        get: { appModel.searchQuery },
                        set: { appModel.searchQueryChanged($0) }
                    )
                )
                .focused($searchFocused)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.primaryText)
                .submitLabel(.search)
                .onSubmit {
                    Task { @MainActor in await appModel.submitSearch() }
                }

                if appModel.isSearching {
                    ProgressView().controlSize(.small)
                } else if !appModel.searchQuery.isEmpty {
                    Button {
                        appModel.clearSearchState(resetQuery: true)
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(theme.secondaryText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .realLiquidGlass(in: Capsule(style: .continuous), tint: theme.accent, tintOpacity: 0.12, interactive: true, fallbackColor: theme.surface)
            .contentShape(Capsule(style: .continuous))
            .onTapGesture { searchFocused = true }
        }
    }

    private var discoverBento: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !appModel.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Recent", subtitle: "Tap to replay search", actionTitle: "Clear") {
                        appModel.clearRecentSearches()
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(appModel.recentSearches, id: \.self) { recent in
                            ChoiceChip(
                                title: recent,
                                systemImage: "clock.arrow.circlepath",
                                isSelected: appModel.searchQuery == recent,
                                tint: theme.accent
                            ) {
                                searchFocused = false
                                Task { @MainActor in await appModel.search(suggestion: recent) }
                            }
                        }
                    }
                }
            }

            SectionHeader(title: "Browse Vibes", subtitle: "Instant visual stations")

            let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: max(2, layout.metrics.gridColumns))
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(categories) { cat in
                    Button {
                        searchFocused = false
                        Task { @MainActor in await appModel.search(suggestion: cat.title) }
                    } label: {
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(LinearGradient(colors: [Color(hex: cat.startHex), Color(hex: cat.endHex)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(height: 92)

                            Image(systemName: cat.symbol)
                                .font(.system(size: 38, weight: .bold))
                                .foregroundStyle(.white.opacity(0.22))
                                .rotationEffect(.degrees(18))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                .padding(10)

                            Text(cat.title)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                                .allowsTightening(true)
                                .multilineTextAlignment(.leading)
                                .padding(14)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .pressScaleFeedback(scale: 0.96)
                }
            }
        }
    }

    @ViewBuilder
    private var resultsBody: some View {
        if appModel.isSearching {
            VStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in LoadingShimmerCard(height: 64) }
            }
        } else if let error = appModel.searchError, appModel.searchResults.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                ErrorBanner(
                    message: error,
                    title: "Couldn’t search YouTube Music",
                    systemImage: "wifi.slash",
                    retryTitle: "Retry"
                ) {
                    Task { @MainActor in await appModel.submitSearch() }
                }
            }
        } else if appModel.searchResults.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                EmptyStateCard(
                    symbol: "magnifyingglass",
                    title: "No results",
                    message: "Try another artist, title or browse card.",
                    actionTitle: "Clear"
                ) {
                    appModel.clearSearchState()
                }
            }
        } else {
            let visible = filteredResults
            VStack(alignment: .leading, spacing: 12) {
                ArtistResultsStrip()
                GlassSegmentedControl(
                    options: SearchResultFilter.allCases,
                    selection: $resultFilter,
                    tint: theme.accent,
                    title: \.title,
                    symbol: \.symbol
                )

                if visible.isEmpty {
                    EmptyStateCard(
                        symbol: resultFilter.symbol,
                        title: "No \(resultFilter.title.lowercased()) matches",
                        message: "None of the results for “\(appModel.searchQuery)” match \(resultFilter.title.lowercased()).",
                        actionTitle: "Show All"
                    ) {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            resultFilter = .all
                        }
                    }
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(visible.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                index: index + 1,
                                isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                                isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                                isFavorite: appModel.isFavorite(trackId: track.id),
                                onPlay: {
                                    Task { @MainActor in
                                        await appModel.play(track: track, in: visible, source: "Search · \(appModel.searchQuery)")
                                    }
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
                                if appModel.downloads.contains(where: { $0.id == track.id }) {
                                    Button(role: .destructive) {
                                        pendingDownloadRemoval = track
                                    } label: {
                                        Label("Remove Download", systemImage: "trash")
                                    }
                                } else {
                                    Button {
                                        appModel.downloadTrack(track)
                                    } label: {
                                        Label("Download for Offline", systemImage: "arrow.down.circle")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}