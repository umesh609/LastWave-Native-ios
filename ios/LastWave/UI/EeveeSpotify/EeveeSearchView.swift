import SwiftUI


struct EeveeSearchView: View {
    private struct CategoryTile: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let startColor: Color
        let endColor: Color
    }

    @Environment(ThemeController.self) private var theme
    @Environment(LayoutPreferences.self) private var layout
    @Environment(LastWaveAppModel.self) private var appModel
    @Environment(\.lastWaveBottomClearance) private var bottomClearance
    @FocusState private var searchFocused: Bool

    @State private var pendingDownloadRemoval: PlayableTrack?

    private var colors: EeveeColors { EeveeColors(theme: theme) }

    private let categories: [CategoryTile] = [
        CategoryTile(id: "pop", title: "Pop", symbol: "music.note", startColor: Color(hex: 0x148A08), endColor: Color(hex: 0x0D5405)),
        CategoryTile(id: "lofi", title: "Lo-fi", symbol: "moon.stars.fill", startColor: Color(hex: 0x503750), endColor: Color(hex: 0x2B1D2B)),
        CategoryTile(id: "bollywood", title: "Bollywood", symbol: "music.mic", startColor: Color(hex: 0xDC148C), endColor: Color(hex: 0x820B53)),
        CategoryTile(id: "hiphop", title: "Hip-Hop", symbol: "flame.fill", startColor: Color(hex: 0xBA5D07), endColor: Color(hex: 0x6F3704)),
        CategoryTile(id: "synth", title: "Synthwave", symbol: "waveform", startColor: Color(hex: 0x8D67AB), endColor: Color(hex: 0x4E3960)),
        CategoryTile(id: "jazz", title: "Jazz", symbol: "music.quarternote.3", startColor: Color(hex: 0x1E3264), endColor: Color(hex: 0x101B38)),
        CategoryTile(id: "classical", title: "Classical", symbol: "pianokeys", startColor: Color(hex: 0x477D95), endColor: Color(hex: 0x284755)),
        CategoryTile(id: "rnb", title: "R&B", symbol: "heart.fill", startColor: Color(hex: 0xE8115B), endColor: Color(hex: 0x8B0A36)),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Search")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(colors.primary)
                    Spacer()
                }
                .padding(.top, 6)

                glassSearchField

                if !appModel.hasSearched {
                    browseCategories
                } else {
                    resultsList
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, bottomClearance + 14)
            .frame(maxWidth: layout.metrics.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .softScrollEdge()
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

    private var glassSearchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(colors.primary)

            TextField(
                "What do you want to listen to?",
                text: Binding(
                    get: { appModel.searchQuery },
                    set: { appModel.searchQueryChanged($0) }
                )
            )
            .focused($searchFocused)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(colors.primary)
            .submitLabel(.search)
            .onSubmit {
                Task { @MainActor in await appModel.submitSearch() }
            }

            if !appModel.searchQuery.isEmpty {
                Button {
                    appModel.clearSearchState(resetQuery: true)
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(colors.secondary)
                        .frame(minWidth: 36, minHeight: 36)
                }
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .eeveeLiquidGlass(in: Capsule(style: .continuous), albumTint: nil, interactive: true, fallback: colors.chip)
        .onTapGesture { searchFocused = true }
    }

    private var browseCategories: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !appModel.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Recent searches")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(colors.primary)
                        Spacer()
                        Button("Clear") { appModel.clearRecentSearches() }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(colors.secondary)
                            .frame(minHeight: 44)
                    }

                    FlowLayout(spacing: 8) {
                        ForEach(appModel.recentSearches, id: \.self) { recent in
                            Button(recent) {
                                searchFocused = false
                                Task { @MainActor in await appModel.search(suggestion: recent) }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(colors.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(colors.chip, in: Capsule())
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("Browse all")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(colors.primary)

                let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: max(2, layout.metrics.gridColumns))
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(categories) { cat in
                        Button {
                            searchFocused = false
                            Task { @MainActor in await appModel.search(suggestion: cat.title) }
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                LinearGradient(
                                    colors: [cat.startColor, cat.endColor],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                Image(systemName: cat.symbol)
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.28))
                                    .rotationEffect(.degrees(18))
                                    .offset(x: 6, y: 6)

                                VStack {
                                    HStack {
                                        Text(cat.title)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.8)
                                            .allowsTightening(true)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                    }
                                    Spacer()
                                }
                                .padding(12)
                            }
                            .frame(height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .pressScaleFeedback(scale: 0.96)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var resultsList: some View {
        if appModel.isSearching {
            VStack(spacing: 10) { ForEach(0..<4, id: \.self) { _ in LoadingShimmerCard(height: 64) } }
        } else if let error = appModel.searchError {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                ErrorBanner(message: error, title: "Search failed", retryTitle: "Retry") {
                    Task { @MainActor in await appModel.submitSearch() }
                }
            }
        } else if appModel.searchResults.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                EmptyStateCard(symbol: "magnifyingglass", title: "No results found", message: "Try checking spelling or searching another artist.", actionTitle: "Clear") {
                    appModel.clearSearchState(resetQuery: true)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ArtistResultsStrip()
                LazyVStack(spacing: 6) {
                ForEach(Array(appModel.searchResults.enumerated()), id: \.element.id) { idx, track in
                    let isCurrent = appModel.playback.state.currentTrack?.id == track.id
                    TrackRow(
                        track: track,
                        index: idx + 1,
                        isCurrent: isCurrent,
                        isPlaying: isCurrent && appModel.playback.state.isPlaying,
                        isFavorite: appModel.isFavorite(trackId: track.id),
                        onPlay: { Task { @MainActor in await appModel.play(track: track, in: appModel.searchResults, source: "Search") } },
                        onFavorite: { Task { @MainActor in await appModel.toggleFavorite(for: track) } },
                        onMore: {
                            appModel.playback.enqueueNext(track)
                            appModel.showToast("Added to queue")
                        }
                    )
                    .contextMenu {
                        Button { Task { @MainActor in await appModel.play(track: track, in: appModel.searchResults, source: "Search") } } label: { Label("Play", systemImage: "play.fill") }
                        Button { appModel.playback.enqueueNext(track) } label: { Label("Add to queue", systemImage: "text.insert") }
                        if appModel.downloads.contains(where: { $0.id == track.id }) {
                            Button(role: .destructive) { pendingDownloadRemoval = track } label: { Label("Remove download", systemImage: "trash") }
                        } else {
                            Button { appModel.downloadTrack(track) } label: { Label("Download", systemImage: "arrow.down.circle") }
                        }
                    }
                }
                }
            }
        }
    }
}