import SwiftUI


enum SearchResultFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case offline
    case favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .offline: return "Offline"
        case .favorites: return "Favorites"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "music.note.list"
        case .offline: return "arrow.down.circle.fill"
        case .favorites: return "heart.fill"
        }
    }
}

struct SearchView: View {
    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var resultFilter: SearchResultFilter = .all
    @State private var pendingDownloadRemoval: PlayableTrack?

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

    private let suggestions = [
        "Lo-fi beats", "K-Pop", "Bollywood", "Jazz", "Phonk",
        "Synthwave", "Classical", "R&B", "Afrobeats", "Piano focus"
    ]

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                header
                searchField
                if !appModel.hasSearched {
                    discoverContent
                } else {
                    resultsContent
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, bottomClearance + 12)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog(
            "Remove download?",
            isPresented: Binding(
                get: { pendingDownloadRemoval != nil },
                set: { if !$0 { pendingDownloadRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Download", role: .destructive) {
                let track = pendingDownloadRemoval
                pendingDownloadRemoval = nil
                if let track {
                    Task { @MainActor in await appModel.removeDownload(track) }
                }
            }
            Button("Cancel", role: .cancel) { pendingDownloadRemoval = nil }
        } message: {
            if let track = pendingDownloadRemoval {
                Text("“\(track.title)” will be removed from this iPhone. You can download it again anytime.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Search")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(theme.primaryText)
            Text("Songs, artists and albums from YouTube Music")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(theme.secondaryText)
        }
        .padding(.top, 4)
    }

    private var searchField: some View {
        SearchInputField(
            placeholder: "What do you want to listen to?",
            text: Binding(
                get: { appModel.searchQuery },
                set: { appModel.searchQueryChanged($0) }
            ),
            onSubmit: {
                Task { @MainActor in await appModel.submitSearch() }
            }
        )
    }


    private var discoverContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !appModel.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Recent Searches", subtitle: "Tap to search again", actionTitle: "Clear") {
                        appModel.clearRecentSearches()
                    }
                    FlowLayout(spacing: 9) {
                        ForEach(appModel.recentSearches, id: \.self) { recent in
                            ChoiceChip(
                                title: recent,
                                systemImage: "clock.arrow.circlepath",
                                isSelected: appModel.searchQuery == recent,
                                tint: theme.accent
                            ) {
                                Task { @MainActor in await appModel.search(suggestion: recent) }
                            }
                        }
                    }
                }
            }

            SectionHeader(title: "Explore", subtitle: "Tap a mood to search instantly")
            FlowLayout(spacing: 9) {
                ForEach(suggestions, id: \.self) { suggestion in
                    ChoiceChip(
                        title: suggestion,
                        systemImage: suggestionSymbol(suggestion),
                        isSelected: appModel.searchQuery == suggestion,
                        tint: theme.accent
                    ) {
                        Task { @MainActor in await appModel.search(suggestion: suggestion) }
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Text("Streaming quality: \(appModel.playback.preferredQuality.displayName)")
                    .font(.system(.caption))
                    .foregroundStyle(theme.secondaryText)
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
    }

    private func suggestionSymbol(_ text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("lo-fi") || lower.contains("piano") { return "moon.stars.fill" }
        if lower.contains("phonk") || lower.contains("synth") { return "bolt.fill" }
        if lower.contains("jazz") || lower.contains("r&b") { return "wineglass.fill" }
        if lower.contains("classical") { return "pianokeys" }
        if lower.contains("k-pop") { return "music.mic" }
        return "music.note"
    }


    @ViewBuilder
    private var resultsContent: some View {
        if appModel.isSearching {
            VStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in
                    LoadingShimmerCard(height: 66)
                }
            }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    ProgressView().tint(theme.accentOnBackground)
                    Text("Searching YouTube Music…")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.top, -26)
            }
            .padding(.top, 22)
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
                    message: "Try a different spelling, an artist name, or one of the suggestions.",
                    actionTitle: "Clear Search"
                ) {
                    appModel.clearSearchState()
                }
            }
        } else {
            let visibleTracks = filteredResults
            VStack(alignment: .leading, spacing: 12) {
                ArtistResultsStrip()
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Top Results")
                            .font(.system(.title3, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                        Text("\(visibleTracks.count) songs for “\(appModel.searchQuery)”")
                            .font(.system(.caption).monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task { @MainActor in
                            guard !visibleTracks.isEmpty else { return }
                            if !appModel.playback.state.queue.shuffleEnabled {
                                appModel.playback.toggleShuffle()
                            }
                            let start = Int.random(in: 0..<visibleTracks.count)
                            await appModel.play(tracks: visibleTracks, startIndex: start, source: "Search · \(appModel.searchQuery)")
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .buttonStyle(SurfaceCapsuleButtonStyle(tint: theme.accentSecondary))
                    .disabled(visibleTracks.isEmpty)
                }

                GlassSegmentedControl(
                    options: SearchResultFilter.allCases,
                    selection: $resultFilter,
                    tint: theme.accent,
                    title: \.title,
                    symbol: \.symbol
                )

                if visibleTracks.isEmpty {
                    EmptyStateCard(
                        symbol: resultFilter.symbol,
                        title: "No \(resultFilter.title.lowercased()) matches",
                        message: "None of the results for “\(appModel.searchQuery)” are in your \(resultFilter.title.lowercased()).",
                        actionTitle: "Show All Results"
                    ) {
                        withAnimation(reduceMotion ? nil : ExpressiveMotion.snappy) {
                            resultFilter = .all
                        }
                    }
                } else {
                Button {
                    Task { @MainActor in
                        guard !visibleTracks.isEmpty else { return }
                        await appModel.play(tracks: visibleTracks, startIndex: 0, source: "Search · \(appModel.searchQuery)")
                    }
                } label: {
                    Label("Play All", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(ProminentButtonStyle())

                LazyVStack(spacing: 8) {
                    ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: appModel.playback.state.currentTrack?.id == track.id,
                            isPlaying: appModel.playback.state.isPlaying && appModel.playback.state.currentTrack?.id == track.id,
                            isFavorite: appModel.isFavorite(trackId: track.id),
                            onPlay: {
                                Task { @MainActor in
                                    await appModel.play(track: track, in: visibleTracks, source: "Search · \(appModel.searchQuery)")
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
