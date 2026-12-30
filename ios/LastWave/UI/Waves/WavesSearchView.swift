import SwiftUI


struct WavesSearchView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all = "All"
        case favorites = "Liked"
        case downloads = "Downloaded"
        var id: String { rawValue }
    }

    var onOpenStats: () -> Void

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @FocusState private var isFocused: Bool

    @State private var scope: Scope = .all
    @State private var pendingDownloadRemoval: PlayableTrack?

    private var colors: WavesColors { WavesColors(theme: theme) }

    private static let moods: [(name: String, symbol: String, color: Color)] = [
        ("Chill", "leaf.fill", .teal),
        ("Focus", "brain.head.profile", .indigo),
        ("Workout", "figure.run", .red),
        ("Party", "party.popper.fill", .cyan),
        ("Feel Good", "sun.max.fill", .orange),
        ("Sleep", "moon.stars.fill", .purple),
        ("Romance", "heart.fill", .pink),
        ("Energy", "bolt.fill", .green),
    ]

    private var localMatches: [PlayableTrack] {
        let pool = scope == .favorites ? appModel.favorites : appModel.downloads
        let q = appModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return pool }
        return pool.filter {
            $0.title.localizedCaseInsensitiveContains(q) ||
            $0.artist.localizedCaseInsensitiveContains(q) ||
            ($0.album?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WavesMetrics.sectionGap) {
                VStack(alignment: .leading, spacing: WavesMetrics.gridGap) {
                    if !isFocused {
                        Text("Search")
                            .wavesFont(.display)
                            .foregroundStyle(colors.primary)
                            .accessibilityAddTraits(.isHeader)
                    }
                    searchField
                }

                if scope == .all {
                    if !appModel.hasSearched {
                        landing
                    } else {
                        WavesSegments(options: Scope.allCases, selection: $scope, title: { $0.rawValue })
                        onlineResults
                    }
                } else {
                    WavesSegments(options: Scope.allCases, selection: $scope, title: { $0.rawValue })
                    localResults
                }
            }
            .padding(.horizontal, WavesMetrics.margin)
            .padding(.top, WavesMetrics.gridGap)
            .padding(.bottom, bottomClearance + 16)
            .frame(maxWidth: WavesMetrics.pageWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
        .scrollDismissesKeyboard(.immediately)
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

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .fontWeight(.semibold)
                .foregroundStyle(colors.secondary)
                .accessibilityHidden(true)

            TextField(
                "Songs, artists, albums",
                text: Binding(
                    get: { appModel.searchQuery },
                    set: { appModel.searchQueryChanged($0) }
                )
            )
            .focused($isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit {
                if scope == .all { Task { @MainActor in await appModel.submitSearch() } }
            }

            if appModel.isSearching { ProgressView() }

            if !appModel.searchQuery.isEmpty {
                Button {
                    appModel.clearSearchState(resetQuery: true)
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(colors.secondary)
                        .frame(width: WavesMetrics.minTapTarget, height: WavesMetrics.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .padding(.trailing, -10)
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 52)
        .wavesLiquidGlass(or: colors.control)
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
    }

    private var landing: some View {
        VStack(alignment: .leading, spacing: WavesMetrics.sectionGap) {
            if !appModel.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    WavesSectionTitle(title: "Recent", actionTitle: "Clear") { appModel.clearRecentSearches() }
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(appModel.recentSearches.prefix(8), id: \.self) { query in
                                Button(query) {
                                    isFocused = false
                                    Task { @MainActor in await appModel.search(suggestion: query) }
                                }
                                .wavesFont(.label)
                                .foregroundStyle(colors.primary)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 38)
                                .background(colors.control, in: Capsule())
                                .frame(minHeight: WavesMetrics.minTapTarget)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

            HStack(spacing: 12) {
                shortcut("Stats", symbol: "chart.bar.fill", action: onOpenStats)
                shortcut("Downloaded", symbol: "arrow.down.circle.fill") { scope = .downloads }
            }

            VStack(alignment: .leading, spacing: 12) {
                WavesSectionTitle(title: "Moods & Genres")
                let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: max(2, layout.metrics.gridColumns))
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(Self.moods, id: \.name) { mood in
                        Button {
                            isFocused = false
                            Task { @MainActor in await appModel.search(suggestion: mood.name) }
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                WavesQuietField(color: mood.color)
                                    .frame(height: 84)
                                HStack(spacing: 6) {
                                    Text(mood.name)
                                        .wavesFont(.section)
                                        .foregroundStyle(colors.primary)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.75)
                                        .allowsTightening(true)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                    Image(systemName: mood.symbol)
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(colors.primary.opacity(0.72))
                                }
                                .padding(14)
                            }
                            .frame(height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func shortcut(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.headline).foregroundStyle(colors.primary)
                Text(title).wavesFont(.button).foregroundStyle(colors.primary)
                Spacer(minLength: 0)
            }
            .wavesCard(padding: 14)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var onlineResults: some View {
        if appModel.isSearching {
            VStack(spacing: 10) { ForEach(0..<4, id: \.self) { _ in LoadingShimmerCard(height: 66) } }
        } else if let error = appModel.searchError {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                ErrorBanner(message: error, title: "Search unavailable", systemImage: "wifi.slash", retryTitle: "Retry") {
                    Task { @MainActor in await appModel.submitSearch() }
                }
            }
        } else if appModel.searchResults.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                EmptyStateCard(symbol: "magnifyingglass", title: "Nothing Found", message: "Try a different song, artist, or keyword.", actionTitle: "Clear") {
                    appModel.clearSearchState(resetQuery: true)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                trackList(appModel.searchResults, source: "Search: \(appModel.searchQuery)")
            }
        }
    }

    @ViewBuilder
    private var localResults: some View {
        let items = localMatches
        if items.isEmpty {
            EmptyStateCard(symbol: scope == .favorites ? "heart" : "arrow.down.circle", title: "No \(scope.rawValue) Tracks", message: "Switch back to All to search YouTube Music.")
        } else {
            trackList(items, source: scope.rawValue)
        }
    }

    private func trackList(_ tracks: [PlayableTrack], source: String) -> some View {
        VStack(spacing: WavesMetrics.connectedGap) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                let isPlaying = isCurrent && appModel.playback.state.isPlaying
                let isFav = appModel.isFavorite(trackId: track.id)

                TrackRow(
                    track: track,
                    index: idx + 1,
                    isCurrent: isCurrent,
                    isPlaying: isPlaying,
                    isFavorite: isFav,
                    onPlay: { Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) } },
                    onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } },
                    onMore: {
                        appModel.playback.enqueueNext(track)
                        appModel.showToast("Added “\(track.title)” to play next")
                    }
                )
                .wavesConnectedRow(index: idx, count: tracks.count, isCurrent: isCurrent)
                .contextMenu {
                    Button { Task { @MainActor in await appModel.play(track: track, in: tracks, source: source) } } label: { Label("Play", systemImage: "play.fill") }
                    Button { appModel.playback.enqueueNext(track) } label: { Label("Play Next", systemImage: "text.insert") }
                    Button { Task { @MainActor in await appModel.toggleFavorite(for: track) } } label: { Label(isFav ? "Remove from Liked" : "Like", systemImage: isFav ? "heart.slash" : "heart") }
                    if appModel.downloads.contains(where: { $0.id == track.id }) {
                        Button(role: .destructive) { pendingDownloadRemoval = track } label: { Label("Remove Download", systemImage: "trash") }
                    } else {
                        Button { appModel.downloadTrack(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
                    }
                }
            }
        }
    }
}