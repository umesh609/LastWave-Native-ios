import SwiftUI

// MARK: - Search View (Wave Signature)

struct ClashSearchView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case online = "All Music"
        case favorites = "Favorites"
        case downloads = "Downloaded"

        var id: String { rawValue }
    }

    private struct ExploreMood: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
    }

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance

    @State private var scope: Scope = .online
    @State private var pendingDownloadRemoval: PlayableTrack?

    private var tokens: WaveColors {
        WaveColors(theme: theme)
    }

    private let moods: [ExploreMood] = [
        ExploreMood(id: "lofi", title: "Lo-fi beats", symbol: "moon.stars.fill", tint: Color(hex: 0x6C63FF)),
        ExploreMood(id: "kpop", title: "K-Pop", symbol: "music.mic", tint: Color(hex: 0xFF4F8B)),
        ExploreMood(id: "bollywood", title: "Bollywood", symbol: "music.mic", tint: Color(hex: 0xFF8A3D)),
        ExploreMood(id: "jazz", title: "Jazz", symbol: "music.quarternote.3", tint: Color(hex: 0x26A69A)),
        ExploreMood(id: "synthwave", title: "Synthwave", symbol: "waveform.path.ecg", tint: Color(hex: 0x9C5CFF)),
        ExploreMood(id: "classical", title: "Classical", symbol: "pianokeys", tint: Color(hex: 0x5C7CFA)),
        ExploreMood(id: "rnb", title: "R&B", symbol: "heart.fill", tint: Color(hex: 0xE64980)),
        ExploreMood(id: "afrobeats", title: "Afrobeats", symbol: "flame.fill", tint: Color(hex: 0xF59F00))
    ]

    private var filteredLocalTracks: [PlayableTrack] {
        let base = scope == .favorites ? appModel.favorites : appModel.downloads
        let query = appModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.artist.localizedCaseInsensitiveContains(query) ||
            ($0.album?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        let metrics = layout.metrics
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                quietField
                WaveSegments(
                    options: Scope.allCases,
                    selection: $scope,
                    label: { $0.rawValue }
                )

                if scope == .online {
                    if !appModel.hasSearched {
                        landingContent
                    } else {
                        onlineResultsContent
                    }
                } else {
                    localResultsContent
                }
            }
            .padding(.horizontal, metrics.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, bottomClearance + 14)
            .frame(maxWidth: metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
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
                Text("“\(track.title)” will be removed from offline storage.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Search")
                .waveFont(.displayHero)
                .foregroundStyle(tokens.primary)
            Text("Catalog search & instant offline filter")
                .waveFont(.rowSubtitle)
                .foregroundStyle(tokens.secondary)
        }
        .padding(.top, 4)
    }

    private var quietField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tokens.secondary)

            TextField(
                "Songs, artists, albums…",
                text: Binding(
                    get: { appModel.searchQuery },
                    set: { appModel.searchQueryChanged($0) }
                )
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(tokens.primary)
            .submitLabel(.search)
            .onSubmit {
                if scope == .online {
                    Task { @MainActor in await appModel.submitSearch() }
                }
            }

            if !appModel.searchQuery.isEmpty {
                Button {
                    appModel.clearSearchState(resetQuery: true)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(tokens.secondary)
                        .frame(minWidth: 36, minHeight: 36)
                }
                .accessibilityLabel("Clear search text")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(tokens.control)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(tokens.hairline, lineWidth: 0.7)
                )
        )
    }

    private var landingContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !appModel.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    WaveSectionTitle(title: "Recent Searches", actionTitle: "Clear") {
                        appModel.clearRecentSearches()
                    }
                    let items = Array(appModel.recentSearches.prefix(6))
                    VStack(spacing: WaveMetrics.rowGap) {
                        ForEach(Array(items.enumerated()), id: \.element) { idx, query in
                            HStack(spacing: 10) {
                                Button {
                                    Task { @MainActor in await appModel.search(suggestion: query) }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(tokens.accentText)
                                        Text(query)
                                            .waveFont(.rowTitle)
                                            .foregroundStyle(tokens.primary)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    appModel.removeRecentSearch(query)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(tokens.secondary)
                                        .frame(width: 36, height: 36)
                                }
                                .accessibilityLabel("Remove \(query)")
                            }
                            .waveConnectedRow(index: idx, count: items.count, horizontalPadding: 14, verticalPadding: 4)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                WaveSectionTitle(title: "Browse Moods", subtitle: "Tap a genre to start searching")
                let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: max(2, min(4, layout.metrics.gridColumns)))
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(moods) { mood in
                        Button {
                            Task { @MainActor in await appModel.search(suggestion: mood.title) }
                        } label: {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Image(systemName: mood.symbol)
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(mood.tint)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(tokens.secondary)
                                }
                                Text(mood.title)
                                    .waveFont(.cardTitle)
                                    .foregroundStyle(tokens.primary)
                                    .lineLimit(1)
                            }
                            .waveCard(padding: 14, radius: 22, tint: mood.tint)
                        }
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var onlineResultsContent: some View {
        if appModel.isSearching {
            VStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { _ in
                    LoadingShimmerCard(height: 68)
                }
            }
        } else if let error = appModel.searchError {
            ErrorBanner(message: error, title: "Search failed", retryTitle: "Retry") {
                Task { @MainActor in await appModel.submitSearch() }
            }
        } else if appModel.searchResults.isEmpty {
            EmptyStateCard(
                symbol: "magnifyingglass",
                title: "Nothing found",
                message: "Try a different song, artist, or keyword.",
                actionTitle: "Clear Search"
            ) {
                appModel.clearSearchState(resetQuery: true)
            }
        } else {
            resultList(tracks: appModel.searchResults, sourceLabel: "Search: \(appModel.searchQuery)")
        }
    }

    @ViewBuilder
    private var localResultsContent: some View {
        let tracks = filteredLocalTracks
        if tracks.isEmpty {
            EmptyStateCard(
                symbol: scope == .favorites ? "heart" : "arrow.down.circle",
                title: scope == .favorites ? "No matching favorites" : "No matching downloads",
                message: "Adjust your filter or switch back to All Music."
            )
        } else {
            resultList(tracks: tracks, sourceLabel: scope.rawValue)
        }
    }

    private func resultList(tracks: [PlayableTrack], sourceLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WaveSectionTitle(title: "Results", subtitle: "\(tracks.count) tracks")
            VStack(spacing: WaveMetrics.rowGap) {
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
                        onPlay: {
                            Task { @MainActor in await appModel.play(track: track, in: tracks, source: sourceLabel) }
                        },
                        onFavorite: {
                            Task { @MainActor in await appModel.toggleFavorite(for: track) }
                        },
                        onMore: {
                            appModel.playback.enqueueNext(track)
                            appModel.showToast("Added “\(track.title)” to play next")
                        }
                    )
                    .waveConnectedRow(
                        index: idx,
                        count: tracks.count,
                        horizontalPadding: 10,
                        verticalPadding: 6,
                        isHighlighted: isCurrent
                    )
                    .contextMenu {
                        Button {
                            Task { @MainActor in await appModel.play(track: track, in: tracks, source: sourceLabel) }
                        } label: {
                            Label("Play Now", systemImage: "play.fill")
                        }
                        Button {
                            appModel.playback.enqueueNext(track)
                            appModel.showToast("Playing next")
                        } label: {
                            Label("Play Next", systemImage: "text.insert")
                        }
                        Button {
                            Task { @MainActor in await appModel.toggleFavorite(for: track) }
                        } label: {
                            Label(isFav ? "Remove from Favorites" : "Add to Favorites", systemImage: isFav ? "heart.slash" : "heart")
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
                                Label("Download", systemImage: "arrow.down.circle")
                            }
                        }
                    }
                }
            }
        }
    }
}